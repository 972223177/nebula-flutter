import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:grpc/grpc.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/generated/nebula/envelope.pb.dart';

import '../../utils/nebula_logger.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';

/// gRPC Isolate 入口函数。
void grpcIsolateMain(SendPort mainSendPort) {
  GrpcIsolate._(mainSendPort)._start();
}

/// 应用层可达性探测（probe）的三态生命周期——**内部状态机，仅控制自身行为**。
///
/// 与对外事件 [ConnectionStateType] 的关系：
/// - 本类是 GrpcIsolate 的"决策中心"，决定：何时发 PING、何时忽略迟到 PONG、
///   何时启动业务心跳。这些细节不应暴露给主 Isolate。
/// - [ConnectionStateType] 是"通知通道"：每个状态变更点（_onPong / _onError /
///   _onDone）按当前 [_HandshakeState] 选择合适的事件类型告知 GrpcEngine。
///
/// 两者不是 1:1 映射——同一个 [failed] 在不同触发路径下对应不同的对外事件：
///   - _onError:           failed → ConnectionStateType.error
///   - _onDone:            failed → ConnectionStateType.disconnected
///   - engine 层连续失败:  failed → ConnectionStateType.fatal（由 engine 自行判定）
///
/// ## 转换表
/// - [probing]：等待 PONG（连接刚建立 / 重连后）
/// - [established]：PONG 已收到，连接可用
/// - [failed]：探测超时 / 流错误 / 服务端 onDone，连接不可用
///
/// 转换入口集中在 `GrpcIsolate._onPong` / `_onError` / `_onDone` / `_onHandshakeTimeout`
/// 四个入口，确保每次状态变更都经过单一职责路径。
enum _HandshakeState { probing, established, failed }

/// 在独立线程中运行 gRPC 双向流。
class GrpcIsolate {
  static final _log = NebulaLogger('GrpcIsolate');
  static const int _protocolVersion = 1;
  static const int _minPingSeconds = 30;
  static const int _maxPingSeconds = 60;

  final SendPort _mainSendPort;
  final ReceivePort _commandPort = ReceivePort();
  final Random _random = Random();

  ClientChannel? _channel;
  ClientCall<List<int>, List<int>>? _call;
  StreamController<List<int>>? _requestController;
  StreamSubscription<List<int>>? _responseSubscription;
  StreamSubscription? _channelConnectionSub;
  Timer? _pingTimer;
  Timer? _handshakeTimeoutTimer;
  static const Duration _handshakeTimeout = Duration(seconds: 5);

  /// Isolate 终止标志——与 [_handshakeState] 跟踪不同层级的生命周期。
  ///
  /// [_handshakeState == failed] 仅表示当前连接不可用，仍可通过新 ConnectCommand
  /// 重连（_connect 会重置为 probing）。
  ///
  /// [_disposed == true] 表示 Isolate 永久销毁，不可逆。在 _disconnect() 中
  /// 先置为 true，再关闭 channel/call，避免清理过程中残余的 _onError/_onDone
  /// 回调通过 _emit 往已失效的 SendPort 发送事件。
  ///
  /// 运行期间 _disposed 始终为 false；仅在 App 退出 → GrpcEngine.dispose()
  /// → DisconnectCommand 时变为 true。
  bool _disposed = false;

  // ──────── 握手状态机 ────────
  // 详见文件顶部 [_HandshakeState] 注释。
  // 状态机初始为 failed（_connect 显式重置为 probing），dispose 也置为 failed。
  // 任意业务事件走 [_onPong] / [_onError] / [_onDone] / [_onHandshakeTimeout]
  // 四个入口，确保每次状态变更都经过单一职责路径。
  _HandshakeState _handshakeState = _HandshakeState.failed;
  /// 连接进行中标志 — 防止 SendRequestCommand 在 _cleanupConnection
  /// 期间命中正在销毁的旧流（_call=null / _requestController 已关闭）。
  bool _connecting = false;



  GrpcIsolate._(this._mainSendPort);

  void _start() {
    _mainSendPort.send(_commandPort.sendPort);
    _commandPort.listen(_onCommand);
  }

  void _onCommand(dynamic message) {
    if (_disposed) return;
    switch (message) {
      case ConnectCommand c:
        _connect(c);
      case SendRequestCommand c:
        // 连接重建期间旧流正在清理，拒绝发送避免命中 null 或已关闭的 controller
        if (_connecting) {
          _emit(ErrorEvent(
            '连接重建中，请稍后重试',
            requestId: c.requestId,
            stackTrace: StackTrace.current.toString(),
          ));
          return;
        }
        _sendRequest(c);
      case DisconnectCommand _:
        _disconnect();
    }
  }

  void _emit(IsolateEvent event) {
    if (!_disposed) _mainSendPort.send(event);
  }

  // ──────── 连接 ────────

  Future<void> _connect(ConnectCommand cmd) async {
    _connecting = true;
    try {
      try {
      _log.info('连接流程开始');
      _log.info('目标地址: ${cmd.host}:${cmd.port}');
      _log.info('gRPC 方法路径: ${ApiMethods.grpcServicePath}');
      _log.info(
        'Metadata 数量: ${cmd.metadata.length} (authorization=${cmd.metadata.containsKey("authorization") ? "已设置" : "未设置"})',
      );
      // _handshakeState: 仍为 failed（旧连接） → probing（下面会重置）
      // 对外事件: connecting（engine 层仅记日志，不改变 bool 连接态）
      _emit(const ConnectionStateEvent(type: ConnectionStateType.connecting));

      // 重置握手状态机为 probing：每次新连接都重新探测应用层可达性。
      _handshakeState = _HandshakeState.probing;

      // 清理旧连接资源（与 _disconnect 共享同一路径）
      await _cleanupConnection();

      _log.info('创建 ClientChannel: ${cmd.host}:${cmd.port}');
      _channel = ClientChannel(
        cmd.host,
        port: cmd.port,
        options: ChannelOptions(
          credentials: kDebugMode
              ? ChannelCredentials.insecure()
              : ChannelCredentials.secure(),
          keepAlive: ClientKeepAliveOptions(
            // 传输层 keepalive: 30~45s jitter（HTTP/2 PING/PONG）
            // 设计目的：避免心跳风暴、扩大探测窗口、规避 NAT/防火墙老化识别
            // 与应用层 PING (Direction.PING, 30~60s jitter) 形成双重心跳
            pingInterval: Duration(seconds: 30 + _random.nextInt(15)),
            timeout: const Duration(seconds: 10),
            permitWithoutCalls: true,
          ),
        ),
      );

      _requestController = StreamController<List<int>>.broadcast();

      final method = ClientMethod<List<int>, List<int>>(
        ApiMethods.grpcServicePath,
        (msg) => msg,
        (data) => data,
      );

      _log.info('调用 createCall 创建双向流');
      _call = _channel!.createCall(
        method,
        _requestController!.stream,
        CallOptions(metadata: cmd.metadata),
      );
      _log.info(
        'createCall 返回: call=$_call, isCancelled=${_call!.isCancelled}',
      );

      // 监听 ClientChannel 的 HTTP/2 传输层状态（gRPC Dart 库内部）
      // 这能告诉我们：HTTP/2 PREFACE/SETTINGS 协商是否完成（ready）、
      // TCP 是否失败（transientFailure）、连接何时被关闭（shutdown）。
      // ready 事件同时用作发送握手 PING 的触发器：此时 gRPC 库已经订阅
      // _requestController.stream，向其 add() 不再会被 broadcast 默默丢弃。
      _log.info('订阅 ClientChannel.onConnectionStateChanged（HTTP/2 传输层）');
      _channelConnectionSub = _channel!.onConnectionStateChanged.listen(
        (state) {
          _log.info('[HTTP/2 传输层] ClientChannel 状态变化: ${state.name}');
          switch (state) {
            case ConnectionState.connecting:
              _log.info('  含义: 正在建立 HTTP/2 连接（TCP 握手 + PREFACE + SETTINGS）');
            case ConnectionState.ready:
              _log.info('  含义: HTTP/2 连接就绪，可收发 DATA 帧');
              if (_handshakeState == _HandshakeState.probing) {
                _log.info('HTTP/2 已 ready，probing 态下发送握手 PING');
                _sendHandshakePing();
              }
            case ConnectionState.transientFailure:
              _log.info('  含义: 临时失败（TCP 失败、超时），gRPC 库会自动重试');
            case ConnectionState.idle:
              _log.info('  含义: 当前无活动 RPC');
            case ConnectionState.shutdown:
              _log.info('  含义: 连接已关闭');
          }
        },
        onError: (Object e) => _log.error(
          'ClientChannel.onConnectionStateChanged 错误: $e',
          error: e,
        ),
      );

      _log.info('订阅 _call.response 流（onResponse/onError/onDone）');
      _responseSubscription = _call!.response.listen(
        _onResponse,
        onError: _onError,
        onDone: _onDone,
        cancelOnError: false,
      );

      // 隐式连接确认：等服务端回 PONG 后才 emit 'connected'。
      // 这避开了 Dart gRPC ClientChannel 惰性连接导致 createCall 立即成功的陷阱——
      // 真正的 EPERM/UNAVAILABLE 会在 PING 发不出去或 PONG 超时时显现。
      //
      // 握手 PING 由 HTTP/2 'ready' 回调触发（_handshakeState == probing → 发 PING），
      // 不在此直接发送：broadcast StreamController 在无 listener 时静默丢弃数据，
      // 'ready' 事件意味着 gRPC 库已订阅 _requestController.stream。
      //
      // 启动兜底超时定时器：若 HTTP/2 始终未 ready 或 PONG 未在 5s 内返回，
      // 则判定探测失败（probing → failed）。
      // 真正发出握手 PING 后，_sendHandshakePing() 会重置该定时器，
      // 让超时窗口从"PING 已发出"开始计时。
      _handshakeTimeoutTimer?.cancel();
      _handshakeTimeoutTimer = Timer(_handshakeTimeout, _onHandshakeTimeout);
      _log.info('连接流程初始化完成（等待 ready + PONG）');
    } catch (e, st) {
      // _handshakeState: 仍为 probing（channel/call 创建失败，未走到 PING/PONG）
      // 对外事件: error — engine 侧触发宽限期+重连
      _log.error('连接失败: $e', error: e, stackTrace: st);
      _log.error(
        '失败时状态: channel=${_channel != null}, call=${_call != null}, requestController=${_requestController != null}',
      );
      _emit(
        ConnectionStateEvent(type: ConnectionStateType.error, message: '$e'),
      );
    }
    } finally {
      _connecting = false;
    }
  }

  void _sendHandshakePing() {
    if (_disposed || _call == null || _call!.isCancelled) {
      _log.warning(
        '握手 PING 取消发送: disposed=$_disposed, call==null=${_call == null}, isCancelled=${_call?.isCancelled}',
      );
      return;
    }
    if (_handshakeState != _HandshakeState.probing) {
      _log.warning('握手 PING 取消发送: 当前态=$_handshakeState（非 probing）');
      return;
    }
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed || !ctrl.hasListener) {
      _log.warning('握手 PING 取消发送: controller 不可用');
      return;
    }
    final env = Envelope(
      direction: Direction.PING,
      protocolVersion: _protocolVersion,
    );
    ctrl.add(env.writeToBuffer());
    // 真正发出 PING 后，重置超时定时器（从 ready 回调触发时才会计时）
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = Timer(_handshakeTimeout, _onHandshakeTimeout);
  }

  void _cancelHandshakeTimeout() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = null;
  }

  // ──────── 发送 ────────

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
      protocolVersion: _protocolVersion,
      request: Request(
        method: cmd.method,
        params: cmd.paramsBytes,
        metadata: cmd.metadata.entries,
      ),
    );
    _log.info(
      '发送请求: requestId=${envelope.requestId}, method=${envelope.request.method}, params=${envelope.request.params.length} bytes, metadata=${envelope.request.metadata}',
    );
    if (ctrl.hasListener) {
      ctrl.add(envelope.writeToBuffer());
      // 每条业务请求本身就是心跳：重置 ping timer，延后下次主动 PING
      if (_handshakeState == _HandshakeState.established) {
        _resetPingTimer();
      }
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

  // ──────── 接收 ────────

  void _onResponse(List<int> data) {
    try {
      final env = Envelope.fromBuffer(data);
      if (env.direction != Direction.PONG) {
        _log.info(
          '收到 envelope: direction=${env.direction.name}, requestId="${env.requestId}"',
        );
      }

      if (env.direction == Direction.RESPONSE) {
        // 业务响应只透传，不参与连接状态判定。
        // 连接状态由 PING/PONG 探测（_HandshakeState）单独控制。
        final resp = env.response;
        _log.info(
          '→ 透传 RESPONSE 到主 Isolate (requestId=${env.requestId}, code=${resp.code})',
        );
        _emit(
          DecodedResponseEvent(
            requestId: env.requestId,
            code: resp.code,
            message: resp.msg,
            resultBytes: resp.result,
          ),
        );
      } else if (env.direction == Direction.PUSH) {
        if (env.hasMessage()) {
          final msg = env.message;
          _log.info(
            '→ 收到 PUSH 事件 (eventType=${msg.eventType.name}, 值=${msg.eventType.value})',
          );
          _emit(
            DecodedPushEvent(eventType: msg.eventType.value, data: msg.payload),
          );
        }
      } else if (env.direction == Direction.PONG) {
        // 收到 PONG → 状态机入口：按当前态决定语义
        _onPong();
      } else if (env.direction == Direction.PING) {
        // 服务端 PING → 立即回 PONG（不参与状态机：服务端主动 PING 已是 established 的隐式证据）
        // _log.info('→ 收到服务端 PING（不回 PONG 会导致服务端 90s 后断开），立即回 PONG');
        _sendPong();
      } else {
        _log.warning(
          '未知 Direction: ${env.direction.name} (值=${env.direction.value})',
        );
      }
    } catch (e, st) {
      _log.error('解析 Envelope 失败: $e，强制标记流损坏', error: e, stackTrace: st);
      // 流数据已损坏（通常是重连后残留帧），标记 failed 并通知引擎
      // 触发重连，避免后续 pending 请求全部傻等 30s 超时
      _handshakeState = _HandshakeState.failed;
      _emit(
        ConnectionStateEvent(
          type: ConnectionStateType.error,
          message: '流数据损坏: $e',
        ),
      );
    }
  }

  /// 状态机入口：收到 PONG。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing → established | 取消超时、启动心跳、emit 'connected' | [ConnectionStateType.connected] |
  /// | established → established | 业务心跳，debug 日志 | — |
  /// | failed → failed | 丢弃（连接已被判定为不可用，迟到 PONG 不可信） | — |
  void _onPong() {
    switch (_handshakeState) {
      case _HandshakeState.probing:
        _handshakeState = _HandshakeState.established;
        _cancelHandshakeTimeout();
        _emit(const ConnectionStateEvent(type: ConnectionStateType.connected));
        _log.info('探测成功：probing → established（收到 PONG，连接可用）');
        _startPingTimer();
        _emit(const PongEvent());
      case _HandshakeState.established:
        // _log.debug('业务层心跳 PONG（established）');
        _emit(const PongEvent());
      case _HandshakeState.failed:
        _log.warning('收到迟到 PONG，但连接已被判定为 failed，丢弃');
    }
  }

  /// 状态机入口：探测超时（5s 内未收到 PONG）。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing → failed | 取消超时、emit error | [ConnectionStateType.error] — engine 侧触发宽限期+重连 |
  /// | 其他 | 忽略 | — |
  void _onHandshakeTimeout() {
    _handshakeTimeoutTimer = null;
    if (_disposed || _handshakeState != _HandshakeState.probing) return;
    _handshakeState = _HandshakeState.failed;
    _log.error(
      '探测超时（${_handshakeTimeout.inSeconds}s 未收到 PONG）：probing → failed',
    );
    _log.error(
      '当前状态: call.isCancelled=${_call?.isCancelled}, requestController.isClosed=${_requestController?.isClosed}',
    );
    _emit(
      ConnectionStateEvent(
        type: ConnectionStateType.error,
        message: '探测超时：未收到 PONG',
      ),
    );
  }

  /// 状态机入口：流错误（HTTP/2 stream 不可用）。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing → failed | 取消超时 | [ConnectionStateType.error] — engine 侧触发宽限期+重连 |
  /// | established → failed | 停止心跳 | [ConnectionStateType.error] |
  /// | failed | 忽略（已经不可用，再次错误无意义） | — |
  void _onError(Object error) {
    if (_disposed) return;
    _log.error('流错误: ${error.runtimeType}: $error');
    switch (_handshakeState) {
      case _HandshakeState.probing:
        _handshakeState = _HandshakeState.failed;
        _cancelHandshakeTimeout();
        _log.error('含义: 探测阶段 gRPC 库已判定 stream 不可用（TCP 失败 / 协议错误 / 服务端拒绝）');
        _emit(
          ConnectionStateEvent(
            type: ConnectionStateType.error,
            message: '$error',
          ),
        );
      case _HandshakeState.established:
        _handshakeState = _HandshakeState.failed;
        _log.error('含义: 已 established 后流中断（网络断开 / 服务端主动 RST）');
        _emit(
          ConnectionStateEvent(
            type: ConnectionStateType.error,
            message: '$error',
          ),
        );
        _stopPingTimer();
      case _HandshakeState.failed:
        _log.warning('failed 态再次收到流错误，忽略');
    }
  }

  /// 状态机入口：流结束（服务端 COMPLETE / 主动关闭 / 网络中断）。
  ///
  /// | _handshakeState | 动作 | 对外事件 |
  /// |---|---|---|
  /// | probing → failed | 取消超时 | [ConnectionStateType.disconnected] |
  /// | established → failed | 停止心跳 | [ConnectionStateType.disconnected] |
  /// | failed | 忽略 | — |
  ///
  /// 与 [_onError] 的关键区别：_onError → error 事件（触发宽限期），
  /// _onDone → disconnected 事件（不经过宽限期，直接标记断开）。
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
        _stopPingTimer();
      case _HandshakeState.failed:
        _log.debug('failed 态收到 onDone，忽略');
    }
  }

  // ──────── 心跳 ────────

  void _startPingTimer() {
    _pingTimer?.cancel();
    _scheduleNextPing();
  }

  void _scheduleNextPing() {
    if (_disposed) return;
    final seconds =
        _minPingSeconds +
        _random.nextInt(_maxPingSeconds - _minPingSeconds + 1);
    // _log.info('下次业务层 PING 将在 ${seconds}s 后');
    _pingTimer = Timer(Duration(seconds: seconds), () {
      _sendPing();
      _scheduleNextPing();
    });
  }

  void _sendPing() {
    if (_call == null || _call!.isCancelled || _disposed) {
      _log.warning(
        '业务层 PING 取消发送: call==null=${_call == null}, isCancelled=${_call?.isCancelled}, disposed=$_disposed',
      );
      return;
    }
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed || !ctrl.hasListener) return;
    final env = Envelope(
      direction: Direction.PING,
      protocolVersion: _protocolVersion,
    );
    ctrl.add(env.writeToBuffer());
  }

  void _sendPong() {
    if (_call == null || _call!.isCancelled || _disposed) {
      _log.warning(
        'PONG 取消发送: call==null=${_call == null}, isCancelled=${_call?.isCancelled}, disposed=$_disposed',
      );
      return;
    }
    final ctrl = _requestController;
    if (ctrl == null || ctrl.isClosed || !ctrl.hasListener) return;
    final env = Envelope(
      direction: Direction.PONG,
      protocolVersion: _protocolVersion,
    );
    ctrl.add(env.writeToBuffer());
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  /// 业务请求成功发送后调用，重置心跳计时：
  /// 业务数据本身就是活性证明，延后下次主动 PING 到 `_minPingSeconds` 之后。
  void _resetPingTimer() {
    _stopPingTimer();
    _scheduleNextPing();
  }

  // ──────── 资源清理（_connect + _disconnect 共用）────────

  /// 释放当前 gRPC 连接的所有资源：timer、订阅、call、channel。
  ///
  /// [_connect] 重连前调用（需 await，确保旧资源释放完毕再创建新连接），
  /// [_disconnect] 永久销毁时调用（disposed=true 后不再需 await，但 await 无害）。
  Future<void> _cleanupConnection() async {
    _log.info(
      '清理连接资源: pingTimer=${_pingTimer != null}, subscription=${_responseSubscription != null}, channelSub=${_channelConnectionSub != null}, call=${_call != null}',
    );
    _stopPingTimer();

    await _channelConnectionSub?.cancel();
    _channelConnectionSub = null;
    await _responseSubscription?.cancel();
    _responseSubscription = null;
    await _requestController?.close();
    _requestController = null;
    try {
      _call?.cancel();
    } catch (_) {
      /* call 已结束 */
    }
    _call = null;
    try {
      await _channel?.shutdown();
    } catch (_) {
      /* channel 已关闭 */
    }
    _channel = null;
  }

  // ──────── 断开 ────────

  void _disconnect() {
    _disposed = true;
    _cancelHandshakeTimeout();
    _handshakeState = _HandshakeState.failed;
    _cleanupConnection(); // fire-and-forget: disposed 已为 true，无需 await
    _commandPort.close();
  }
}
