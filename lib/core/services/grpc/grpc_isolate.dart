import 'dart:async';
import 'dart:isolate';

import 'package:grpc/grpc.dart';
import 'package:http2/http2.dart' as http2;
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/generated/nebula/envelope.pb.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_command.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_transport_config.dart';
import 'package:nebula_flutter/core/services/grpc/http2_error_codes.dart';

/// gRPC Isolate 入口函数。
///
/// 用 [runZonedGuarded] 包裹 isolate 主体：所有未捕获的 async 异常经 zone
/// 兜底后 log + emit [ConnectionStateEvent]（type=error）回主 isolate，触发
/// 上层感知与重连，避免 isolate 因 `Isolate.spawn` 默认的
/// `errorsAreFatal: true` 直接死亡、连接状态机永久卡死。
///
/// 设计约束：
/// - isolate 设计上跟应用同寿（仅 [GrpcConnection.dispose] 主动 kill）；
///   zone 兜底是最后一道防线，不应成为常态路径。
/// - onError 内 emit 走 [SendPort.send] 直接调用，**不**经过
///   [GrpcIsolate._emit]（避免依赖 isolate 实例字段 / [_disposed] 状态，
///   简化生命周期--onError 触发时 isolate 实例的内部状态可能不一致）。
/// - 主 isolate ReceivePort 可能已关闭（dispose 路径），send 失败时静默吞掉，
///   避免 zone 兜底链路再抛异常导致 isolate 仍被 kill。
void grpcIsolateMain(SendPort mainSendPort) {
  final log = const NebulaLogger('GrpcIsolate');
  runZonedGuarded(
    () {
      GrpcIsolate._(mainSendPort)._start();
    },
    (error, stackTrace) {
      log.fatal(
        'Isolate 未捕获异常（zone 兜底，isolate 仍存活，已通知主 isolate）',
        error: error,
        stackTrace: stackTrace,
      );
      try {
        mainSendPort.send(
          ConnectionStateEvent(
            type: ConnectionStateType.error,
            message: 'Isolate 未捕获异常: $error',
          ),
        );
      } catch (_) {
        // 主 isolate ReceivePort 已关闭（App 退出 / dispose），
        // 无法通知；log 已记录，zone 兜底成功避免 isolate 死亡。
      }
    },
  );
}

/// 有界执行：封装 `await fn()` 并施加超时，超时 / 异常均吞掉、正常返回，
/// 保证调用方（[_connect] 的 cleanup）不会被底层 transport 挂死。
///
/// 用于 [ClientChannel.shutdown] 在死网络下（如进入后台后 socket 失效）可能
/// 长时间挂起的情形——一旦 `_connect` 卡在 cleanup，[_HandshakeState] 永久停在
/// probing，屏蔽后续所有重连（重连死锁）。详见 [ConnectionConfig.channelShutdownTimeout]。
Future<void> guardedAwait(
  Future<void> Function() fn,
  Duration timeout,
  NebulaLogger log,
) async {
  try {
    await fn().timeout(timeout);
  } on TimeoutException {
    final dur = timeout.inSeconds > 0
        ? '${timeout.inSeconds}s'
        : '${timeout.inMilliseconds}ms';
    log.warning('操作超时（$dur），强制继续');
  } catch (e) {
    log.warning('操作异常（忽略，继续）: $e');
  }
}

/// 资源清理的单个步骤：[action] 抛异常时不中断后续清理步骤，仅 log 后继续。
///
/// 与 [guardedAwait] 的关键区别：本方法**无超时**，专用于"异常不传播"语义；
/// [guardedAwait] 同时治"挂起"（含 timeout）。两者职责不同，不强行合并。
///
/// 使用场景：[GrpcIsolate._cleanupConnection] 内 3 个 await
/// （subscription.cancel / controller.close）若单个抛异常，原代码会让
/// `_cleanupConnection` 提前中断 -> 后续资源（call / channel）不释放 ->
/// 资源泄漏 + `_handshakeState` 卡在 probing -> 重连死锁。包 [cleanupStep]
/// 后单个步骤失败不影响后续清理完整性。
Future<void> cleanupStep(
  String label,
  Future<void> Function() action,
  NebulaLogger log,
) async {
  try {
    await action();
  } catch (e, st) {
    // 与 guardedAwait 一致：异常 swallow 走 warning（不带 error/stackTrace
    // 命名参数，NebulaLogger.warning 仅接收 message）。完整堆栈已在 message 中
    // 包含 $e，st 由调用方 debug 时手动追踪。
    log.warning('$label 异常（忽略，继续）: $e\n$st');
  }
}

/// 应用层可达性探测（probe）的三态生命周期--**内部状态机，仅控制自身行为**。
///
/// 与对外事件 [ConnectionStateType] 的关系：
/// - 本类是 GrpcIsolate 的"决策中心"，决定：何时发 PING、何时忽略迟到 PONG。
///   业务心跳由 [ConnectionHealthMonitor] 管理，isolate 仅保留握手探测。
/// - [ConnectionStateType] 是"通知通道"：每个状态变更点（_onPong / _onError /
///   _onDone）按当前 [_HandshakeState] 选择合适的事件类型告知 GrpcConnection。
///
/// 两者不是 1:1 映射--同一个 [failed] 在不同触发路径下对应不同的对外事件：
///   - _onError:           failed -> ConnectionStateType.error
///   - _onDone:            failed -> ConnectionStateType.disconnected
///   - engine 层连续失败:  failed -> ConnectionStateType.fatal（由 engine 自行判定）
///
/// ## 转换表
/// - [probing]：等待 PONG（连接刚建立 / 重连后）
/// - [established]：PONG 已收到，连接可用
/// - [failed]：探测超时 / 流错误 / 服务端 onDone，连接不可用
///
/// 转换入口集中在 `GrpcIsolate._onPong` / `_onError` / `_onDone` /
/// `_onHandshakeTimeout` 四个入口，确保每次状态变更都经过单一职责路径。
enum _HandshakeState { probing, established, failed }

/// 在独立线程中运行 gRPC 双向流。
class GrpcIsolate {
  /// Isolate 级 logger，标签 'GrpcIsolate'。
  static final _log = const NebulaLogger('GrpcIsolate');

  /// 主 Isolate 的 SendPort，所有对外事件（连接状态 / 响应 / 推送 / 错误）
  /// 经 [_emit] 由此端口回传主 Isolate。
  final SendPort _mainSendPort;

  /// Isolate 内部命令端口：接收主 Isolate 发来的 ConnectCommand / SendRequestCommand
  /// / SendPingCommand / DisconnectCommand，由 [_start] 启动监听。
  final ReceivePort _commandPort = ReceivePort();

  /// HTTP/2 客户端通道（dart-grpc 的 ClientChannel）。
  /// 每次 [_connect] 重建，[_cleanupConnection] 释放；为 null 表示当前无通道。
  ClientChannel? _channel;

  /// 双向流调用句柄（bidi call）。承载 REQUEST/PING 上行与
  /// RESPONSE/PUSH/PONG 下行；为 null 表示流未建立。
  ClientCall<List<int>, List<int>>? _call;

  /// 上行 Envelope 流控制器：[_sendRequest] / [_sendHandshakePing] / [_sendPong]
  /// / [_sendApplicationPing] 经此写入双向流。为 null / 已关闭表示不可上行。
  StreamController<List<int>>? _requestController;

  /// 双向流响应订阅（response.listen），回调 [_onEnvelope] / [_onError] / [_onDone]。
  /// 取消并置 null 即断开下行。
  StreamSubscription<List<int>>? _responseSubscription;

  /// HTTP/2 传输层连接状态订阅（onConnectionStateChanged）。
  /// ready 态下且处于 probing 时触发 [_sendHandshakePing]。
  StreamSubscription? _channelConnectionSub;

  /// Isolate 终止标志--与 [_handshakeState] 跟踪不同层级的生命周期。
  ///
  /// [_handshakeState == failed] 仅表示当前连接不可用，仍可通过新 ConnectCommand
  /// 重连（_connect 会重置为 probing）。
  ///
  /// [_disposed == true] 表示 Isolate 永久销毁，不可逆。在 _disconnect() 中
  /// 先置为 true，再关闭 channel/call，避免清理过程中残余的 _onError/_onDone
  /// 回调通过 _emit 往已失效的 SendPort 发送事件。
  ///
  /// 运行期间 _disposed 始终为 false；仅在 App 退出 -> GrpcConnection.dispose()
  /// -> DisconnectCommand 时变为 true。
  bool _disposed = false;

  // ──────── 握手状态机 ────────
  // 详见文件顶部 [_HandshakeState] 注释。
  // 状态机初始为 failed（_connect 显式重置为 probing），dispose 也置为 failed。
  // 任意业务事件走 [_onPong] / [_onError] / [_onDone] / [_onHandshakeTimeout]
  // 四个入口，确保每次状态变更都经过单一职责路径。
  _HandshakeState _handshakeState = _HandshakeState.failed;

  /// 握手超时 Timer（D-13/D-14 内联化：业务心跳由 ConnectionHealthMonitor 管理，
  /// isolate 仅保留握手探测）。
  Timer? _handshakeTimeoutTimer;

  GrpcIsolate._(this._mainSendPort);

  // ════════════════════════════════════════════════════
  // 入口 / 命令分发（isolate 启动 + 双向消息入口）
  // ════════════════════════════════════════════════════

  void _start() {
    _mainSendPort.send(_commandPort.sendPort);
    _commandPort.listen(_onCommand);
  }

  void _onCommand(dynamic message) {
    if (_disposed) return;
    switch (message) {
      case ConnectCommand c:
        // probing 态：_connect() 正在执行 HTTP/2 握手 + PING/PONG，
        // 此时重复发起 ConnectCommand 会打断进行中的连接，跳过。
        // failed 态：首次连接或前次连接失败后重连 -> 允许。
        // established 态：用户主动切换 IP，需重建 ClientChannel -> 允许。
        if (_handshakeState == _HandshakeState.probing) {
          _log.info('连接正在进行中(probing)，忽略重复的 ConnectCommand');
          return;
        }
        _connect(c);
      case SendRequestCommand c:
        if (_handshakeState != _HandshakeState.established) {
          _emit(
            ErrorEvent(
              '连接未就绪: $_handshakeState',
              requestId: c.requestId,
              stackTrace: StackTrace.current.toString(),
            ),
          );
          return;
        }
        _sendRequest(c);
      case SendPingCommand c:
        _sendApplicationPing(c);
      case DisconnectCommand _:
        _disconnect();
    }
  }

  void _emit(IsolateEvent event) {
    if (!_disposed) _mainSendPort.send(event);
  }

  // ════════════════════════════════════════════════════
  // 私有 — 连接建立
  // ════════════════════════════════════════════════════

  Future<void> _connect(ConnectCommand cmd) async {
    _emit(const ConnectionStateEvent(type: ConnectionStateType.connecting));
    _handshakeState = _HandshakeState.probing;
    await _cleanupConnection();
    // C2: 清理期间可能已被 dispose（App 退出），后续不再创建新连接。
    if (_disposed) return;

    try {
      _createChannel(cmd);
      _setupBidiStream(cmd);
      _subscribeChannelState();
      _subscribeResponse();
      _startHandshakeTimeout();
      _log.info('连接流程初始化完成（等待 ready + PONG）');
    } catch (e, st) {
      _log.error('连接失败: $e', error: e, stackTrace: st);
      _emit(
        ConnectionStateEvent(
          type: ConnectionStateType.error,
          message: '$e',
          grpcStatusCode: e is GrpcError ? e.code : null,
        ),
      );
    }
  }

  void _createChannel(ConnectCommand cmd) {
    _channel = ClientChannel(
      cmd.host,
      port: cmd.port,
      options: GrpcTransportConfig.channelOptions,
    );
    _log.info('创建 ClientChannel: ${cmd.host}:${cmd.port}');
  }

  void _setupBidiStream(ConnectCommand cmd) {
    _requestController = StreamController<List<int>>.broadcast();
    final method = ClientMethod<List<int>, List<int>>(
      ApiMethods.grpcServicePath,
      (msg) => msg,
      (data) => data,
    );
    _call = _channel!.createCall(
      method,
      _requestController!.stream,
      CallOptions(metadata: cmd.metadata),
    );
  }

  void _subscribeChannelState() {
    _channelConnectionSub = _channel!.onConnectionStateChanged.listen(
      (state) {
        _log.info('[HTTP/2 传输层] 状态: ${state.name}');
        if (state == ConnectionState.ready &&
            _handshakeState == _HandshakeState.probing) {
          _sendHandshakePing();
        }
      },
      onError: (Object e) =>
          _log.error('ClientChannel.onConnectionStateChanged 错误: $e'),
    );
  }

  void _subscribeResponse() {
    _responseSubscription = _call!.response.listen(
      _onEnvelope,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  // ════════════════════════════════════════════════════
  // 私有 — 发送（主 Isolate → 双向流）
  // ════════════════════════════════════════════════════

  /// 主 Isolate 发来的是结构化请求描述（method + params + metadata），
  /// 在此内部组装 Envelope 并写入双向流。
  /// Envelope 类型不外泄到主 Isolate，保留 CONN-02 边界约束。
  void _sendRequest(SendRequestCommand cmd) {
    if (_call == null || _call!.isCancelled || _disposed) {
      _emit(
        ErrorEvent(
          '连接未就绪',
          requestId: cmd.requestId,
          stackTrace: StackTrace.current.toString(),
        ),
      );
      return;
    }
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed) {
      _emit(
        ErrorEvent(
          'requestController 已关闭',
          requestId: cmd.requestId,
          stackTrace: StackTrace.current.toString(),
        ),
      );
      return;
    }
    final envelope = Envelope(
      direction: Direction.REQUEST,
      requestId: cmd.requestId,
      protocolVersion: GrpcTransportConfig.protocolVersion,
      request: Request(
        method: cmd.method,
        params: cmd.paramsBytes,
        metadata: cmd.metadata.entries,
      ),
    );
    if (ctrl.hasListener) {
      ctrl.add(envelope.writeToBuffer());
      // 业务心跳由 ConnectionHealthMonitor 管理，isolate 不再重置心跳 timer
    } else {
      _log.warning('requestController 无 listener，丢弃请求: ${envelope.requestId}');
      _emit(
        ErrorEvent(
          'requestController 无 listener',
          requestId: cmd.requestId,
          stackTrace: StackTrace.current.toString(),
        ),
      );
    }
  }

  // ════════════════════════════════════════════════════
  // 私有 — 接收（双向流 → 主 Isolate + 状态机）
  // ════════════════════════════════════════════════════

  // 处理来自服务端的所有 Envelope 帧（RESPONSE / PUSH / PING / PONG），
  // 通过 switch 分发到 _handleResponse / _handlePush / _onPong / _sendPong。
  void _onEnvelope(List<int> data) {
    try {
      final env = Envelope.fromBuffer(data);
      switch (env.direction) {
        case Direction.RESPONSE:
          _handleResponse(env);
        case Direction.PUSH:
          _handlePush(env);
        case Direction.PONG:
          // 静默：业务心跳高频，仅握手成功/失败时输出日志（_onPong 内部）
          _onPong();
        case Direction.PING:
          // 静默：服务端主动 PING 已是 established 隐式证据，秒回即可
          _sendPong();
        case Direction.REQUEST:
          // 异常路径：服务端不应返回 REQUEST 方向
          _log.warning('收到 REQUEST 方向的 envelope，已丢弃');
        case Direction.DIRECTION_UNSPECIFIED:
          _log.warning('收到未指定方向的 envelope，已丢弃');
      }
    } on Exception catch (e, st) {
      _onStreamCorrupted(e, st);
    }
  }

  /// 业务响应：透传到主 Isolate，不参与连接状态判定
  /// （连接状态由 PING/PONG 探测单独控制）。
  void _handleResponse(Envelope env) {
    final resp = env.response;
    _emit(
      ResponseEvent(
        requestId: env.requestId,
        code: resp.code,
        message: resp.msg,
        resultBytes: resp.result,
      ),
    );
  }

  /// 服务端推送：按 eventType 分发到主 Isolate 的订阅者。
  void _handlePush(Envelope env) {
    if (!env.hasMessage()) return;
    final msg = env.message;
    _emit(DecodedPushEvent(eventType: msg.eventType.value, data: msg.payload));
  }

  /// 流数据损坏（通常是重连后残留帧）：
  /// 强制标记 failed -> 触发重连，避免后续 pending 请求傻等 30s 超时。
  void _onStreamCorrupted(Exception e, StackTrace st) {
    _log.error('解析 Envelope 失败: $e，强制标记流损坏', error: e, stackTrace: st);
    _handshakeState = _HandshakeState.failed;
    _emit(
      ConnectionStateEvent(
        type: ConnectionStateType.error,
        message: '流数据损坏: $e',
      ),
    );
  }

  // ════════════════════════════════════════════════════
  // 私有 — 握手状态机入口
  // ════════════════════════════════════════════════════

  /// 状态机入口：收到 PONG。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing -> established | 取消超时、emit 'connected' + PongEvent | [ConnectionStateType.connected] |
  /// | established -> established | 转发 PongEvent 给 Monitor | - |
  /// | failed -> failed | 丢弃（连接已被判定为不可用，迟到 PONG 不可信） | - |
  void _onPong() {
    switch (_handshakeState) {
      case _HandshakeState.probing:
        _handshakeState = _HandshakeState.established;
        _cancelHandshakeTimeout();
        _emit(const ConnectionStateEvent(type: ConnectionStateType.connected));
        _log.info('探测成功：probing -> established（收到 PONG，连接可用）');
        // 业务心跳由 ConnectionHealthMonitor 管理，isolate 不再启动心跳周期
        _emit(const PongEvent());
      case _HandshakeState.established:
        // 业务 PONG: 转发给 ConnectionHealthMonitor 计算延迟
        _emit(const PongEvent());
      case _HandshakeState.failed:
        _log.warning('收到迟到 PONG，但连接已被判定为 failed，丢弃');
    }
  }

  /// 状态机入口：探测超时（5s 内未收到 PONG）。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing -> failed | 取消超时、emit error | [ConnectionStateType.error] - engine 侧触发宽限期+重连 |
  /// | 其他 | 忽略 | - |
  void _onHandshakeTimeout() {
    if (_disposed || _handshakeState != _HandshakeState.probing) return;
    _handshakeState = _HandshakeState.failed;
    _log.error(
      '探测超时（${GrpcTransportConfig.handshakeTimeout.inSeconds}s 未收到 PONG）：probing -> failed',
    );
    _log.error(
      '当前状态: call.isCancelled=${_call?.isCancelled}, requestController.isClosed=${_requestController?.isClosed}',
    );
    _emit(
      const ConnectionStateEvent(
        type: ConnectionStateType.error,
        message: '探测超时：未收到 PONG',
      ),
    );
  }

  /// 状态机入口：流错误（HTTP/2 stream 不可用）。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing -> failed | 取消超时 | [ConnectionStateType.error] - engine 侧触发宽限期+重连 |
  /// | established -> failed | emit error | [ConnectionStateType.error] |
  /// | failed | 忽略（已经不可用，再次错误无意义） | - |
  void _onError(Object error) {
    if (_disposed) return;
    // P0-G1: 异常语义化包装。按异常类型分流（见 Http2ErrorCode.toFriendlyMessage）：
    // - GrpcError → "gRPC 服务错误（<codeName>）..."
    // - StreamTransportException（RST_STREAM）→ "数据流被服务端重置（HTTP/2 RST_STREAM ...）"
    // - TransportConnectionException（GOAWAY）→ "服务端主动断开连接（HTTP/2 GOAWAY）"
    final friendly = Http2ErrorCode.toFriendlyMessage(error);
    final message = friendly ?? '$error';
    // isGoAway 仅当连接级 GOAWAY（TransportConnectionException）才为真——
    // 不能再用 `friendly != null` 代理（friendly 对 GrpcError / RST_STREAM
    // 也非 null，它们都不是"连接级主动断开"）。直接用 `is` 类型判断
    // （http2 包已在本文件 import）。
    final isGoAway = error is http2.TransportConnectionException;
    // F3: 提取 gRPC 状态码用于诊断（friendly 消息不含原始 code）
    final grpcStatusCode = error is GrpcError ? error.code : null;
    _log.error(
      '流错误: ${error.runtimeType}: $error '
      '| friendly=$friendly | grpcCode=$grpcStatusCode | isGoAway=$isGoAway',
    );
    switch (_handshakeState) {
      case _HandshakeState.probing:
        _handshakeState = _HandshakeState.failed;
        _cancelHandshakeTimeout();
        _log.error('含义: 探测阶段 gRPC 库已判定 stream 不可用（TCP 失败 / 协议错误 / 服务端拒绝）');
        _emit(
          ConnectionStateEvent(
            type: ConnectionStateType.error,
            message: message,
            isGoAway: isGoAway,
            grpcStatusCode: grpcStatusCode,
          ),
        );
      case _HandshakeState.established:
        _handshakeState = _HandshakeState.failed;
        _log.error('含义: 已 established 后流中断（网络断开 / 服务端主动 RST）');
        _emit(
          ConnectionStateEvent(
            type: ConnectionStateType.error,
            message: message,
            isGoAway: isGoAway,
            grpcStatusCode: grpcStatusCode,
          ),
        );
      // 业务心跳由 ConnectionHealthMonitor 管理，isolate 不再停止心跳
      case _HandshakeState.failed:
        _log.warning('failed 态再次收到流错误，忽略');
    }
  }

  /// 状态机入口：流结束（服务端 COMPLETE / 主动关闭 / 网络中断）。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing -> failed | 取消超时 | [ConnectionStateType.disconnected] |
  /// | established -> failed | emit disconnected | [ConnectionStateType.disconnected] |
  /// | failed | 忽略 | - |
  ///
  /// 与 [_onError] 的关键区别：_onError -> error 事件（触发宽限期），
  /// _onDone -> disconnected 事件（不经过宽限期，直接标记断开）。
  void _onDone() {
    if (_disposed) return;
    switch (_handshakeState) {
      case _HandshakeState.probing:
        _handshakeState = _HandshakeState.failed;
        _cancelHandshakeTimeout();
        _log.warning('onDone：探测阶段流被关闭（服务端拒绝 / 网络中断）');
        _emit(
          const ConnectionStateEvent(type: ConnectionStateType.disconnected),
        );
      case _HandshakeState.established:
        _handshakeState = _HandshakeState.failed;
        _cancelHandshakeTimeout();
        _log.warning('onDone：established 后流被关闭（服务端 COMPLETE / RST / 网络中断）');
        _emit(
          const ConnectionStateEvent(type: ConnectionStateType.disconnected),
        );
      // 业务心跳由 ConnectionHealthMonitor 管理，isolate 不再停止心跳
      case _HandshakeState.failed:
        _log.debug('failed 态收到 onDone，忽略');
    }
  }

  // ════════════════════════════════════════════════════
  // 私有 — 资源清理（_connect + _disconnect 共用）
  // ════════════════════════════════════════════════════

  /// 释放当前 gRPC 连接的所有资源：timer、订阅、call、channel。
  ///
  /// [_connect] 重连前调用（需 await，确保旧资源释放完毕再创建新连接），
  /// [_disconnect] 永久销毁时调用（disposed=true 后不再需 await，但 await 无害）。
  Future<void> _cleanupConnection() async {
    _log.info(
      '清理连接资源: subscription=${_responseSubscription != null}, channelSub=${_channelConnectionSub != null}, call=${_call != null}',
    );
    // 业务心跳由 ConnectionHealthMonitor 管理，isolate 不再停止心跳
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = null;

    await cleanupStep(
      '取消 channelConnectionSub',
      () async {
        await _channelConnectionSub?.cancel();
      },
      _log,
    );
    _channelConnectionSub = null;
    await cleanupStep(
      '关闭 responseSubscription',
      () async {
        await _responseSubscription?.cancel();
      },
      _log,
    );
    _responseSubscription = null;
    await cleanupStep(
      '关闭 requestController',
      () async {
        await _requestController?.close();
      },
      _log,
    );
    _requestController = null;
    try {
      _call?.cancel();
    } catch (e) {
      _log.debug('关闭 gRPC call 时异常（可能已结束）: $e');
    }
    _call = null;
    // C1: 死网络（进入后台后 socket 失效）下 grpc-dart 优雅 shutdown 可能长时间
    // 挂起，卡住 _connect 的 cleanup -> _handshakeState 永久 probing -> 重连死锁。
    // 用 guardedAwait 施加超时：超时则转 terminate() 强制释放底层 socket。
    await guardedAwait(
      () async {
        final ch = _channel;
        if (ch == null) return;
        try {
          await ch.shutdown().timeout(ConnectionConfig.channelShutdownTimeout);
          _log.info('底层 socket 已优雅释放 (shutdown)');
        } on TimeoutException {
          // shutdown 在超时内未返回（死网络典型表现），优雅关闭失败 ->
          // 强制 terminate() 释放底层 socket。terminate() 是 Future，必须 await，
          // 否则其完成时机不可控、下方"已强制释放"日志会失真。
          _log.warning(
            'channel.shutdown() 在 ${ConnectionConfig.channelShutdownTimeout} 内未返回，'
            '强制 terminate() 释放底层 socket',
          );
          await ch.terminate();
          _log.info('底层 socket 已强制释放 (terminate)');
        }
      },
      ConnectionConfig.channelShutdownTimeout,
      _log,
    );
    _channel = null;
  }

  // ════════════════════════════════════════════════════
  // 私有 — 断开（永久销毁）
  // ════════════════════════════════════════════════════

  Future<void> _disconnect() async {
    _disposed = true;
    _cancelHandshakeTimeout();
    _handshakeState = _HandshakeState.failed;
    // C2: 先完整释放连接资源（channel/call 等），再关闭命令端口，
    // 避免关闭端口后仍可能有命令进入并使用半清理的 _channel。
    await _cleanupConnection();
    _commandPort.close();
  }

  // ════════════════════════════════════════════════════
  // 私有 — 握手探测 / 心跳 PING-PONG 内联方法（D-13/D-14 内联化）
  // ════════════════════════════════════════════════════

  /// 启动握手超时 Timer（5s），超时后调用 [_onHandshakeTimeout]。
  void _startHandshakeTimeout() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer =
        Timer(GrpcTransportConfig.handshakeTimeout, _onHandshakeTimeout);
  }

  /// 取消握手超时 Timer。
  void _cancelHandshakeTimeout() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = null;
  }

  /// 发送握手 PING（HTTP/2 ready 后立即发送，等待 PONG 确认连接可用）。
  void _sendHandshakePing() {
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed) {
      _log.warning('_sendHandshakePing: requestController 不可用');
      return;
    }
    final envelope = Envelope(
      direction: Direction.PING,
      protocolVersion: GrpcTransportConfig.protocolVersion,
    );
    ctrl.add(envelope.writeToBuffer());
    _log.debug('_sendHandshakePing: PING 已发送');
  }

  /// 回复服务端 PING（发送 PONG Envelope）。
  void _sendPong() {
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed) return;
    final envelope = Envelope(
      direction: Direction.PONG,
      protocolVersion: GrpcTransportConfig.protocolVersion,
    );
    ctrl.add(envelope.writeToBuffer());
  }

  /// 发送业务心跳 PING（Phase 26 D-XX 协议切换）。
  ///
  /// 与 [_sendHandshakePing] 的关键区别：
  /// - **不更新状态机**：本方法只写 `Direction.PING` envelope 不动 [_handshakeState]，
  ///   也不会启动/取消握手超时 timer；
  /// - **服务端语义**：服务端收到 `Direction.PING` 会**续保 Presence online TTL**，
  ///   保证客户端"在线"状态不静默过期——`system/ping`（Request/Dispatcher）路径**不会**续 TTL；
  /// - **响应路径**：服务端 PONG 经 [`Envelope.direction == Direction.PONG`] 路径
  ///   走 [_onPong]（established 态）转发为 [PongEvent]，由 [HeartbeatService] 订阅。
  ///
  /// 失败静默：连接未就绪 / controller 已关闭 / 已 disposed 时跳过 emit，
  /// 避免打断上层调度（HeartbeatService 每 30~60s 重试）。
  void _sendApplicationPing(SendPingCommand cmd) {
    if (_disposed) return;
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed) {
      _log.debug('_sendApplicationPing: requestController 不可用，跳过');
      return;
    }
    if (!ctrl.hasListener) {
      _log.debug('_sendApplicationPing: requestController 无 listener，跳过');
      return;
    }
    final envelope = Envelope(
      direction: Direction.PING,
      requestId: cmd.requestId,
      protocolVersion: GrpcTransportConfig.protocolVersion,
    );
    ctrl.add(envelope.writeToBuffer());
    _log.debug('_sendApplicationPing: PING 已发送 (requestId=${cmd.requestId})');
  }
}
