import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../constants/api_methods.dart';
import '../../error/app_exceptions.dart';
import '../../errors/heartbeat_failure.dart';
import '../../utils/nebula_logger.dart';
import '../server_clock.dart';
import 'buffered_request.dart';
import 'grpc_host_resolver.dart';
import 'grpc_isolate.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';
import 'grpc_reconnect_handler.dart';
import 'pending_pool.dart';
import 'reconnect_strategy.dart';

/// 重连意图：决定 [GrpcConnection.forceReconnect] 是否复位连接生命周期。
///
/// - [recovery]：断连恢复（GOAWAY / 前台恢复 / 手动重试 / 自动退避）—— 连接成功后
///   视为"断连恢复"，触发离线补偿。
/// - [hardReset]：硬重置（switchHost / 登出吊销）—— 随后的连接视为"首次连接"，
///   不触发离线补偿（无离线窗口，避免跨 host 串数据 / 登出后无谓重同步）。
///
/// 无默认值，强制调用方显式声明意图，杜绝"忘记传 false 静默跨 host 补偿"类 P0 bug。
enum ReconnectReason { recovery, hardReset }

/// 连接生命周期状态机（取代旧 `_connected` + `_hadEstablishedConnection` 两布尔）。
///
/// - [initial]：从未建立过连接（== 旧 `_hadEstablishedConnection == false`）
/// - [connected]：当前 channel 已 up（== 旧 `_connected == true`）
/// - [dropped]：曾连上后掉线（== 旧 `_connected == false && _hadEstablishedConnection == true`）
enum LifecyclePhase {
  initial,
  connected,
  dropped,
}

/// gRPC 连接层（Phase 23 ENGINE-SPLIT — Plan-2）。
///
/// ## 双层职责
/// ```
/// GrpcCodec（序列化）→ GrpcCaller（分发, Plan-2）→ GrpcConnection（连接, Plan-1）→ GrpcIsolate（网络）
///                          ├── PendingPool           ├── channel + Isolate 生命周期
///                          └── sendBuffer            ├── 重连编排 (GrpcReconnectHandler)
///                                                     ├── 4 connection state Stream
///                                                     └── 3 inbound typed Stream (Plan-2)
/// ```
///
/// 当前阶段（Plan-2）：
/// - Connection 完成方案 X 改造：内部 switch 分流 typed events 后 add 到私有 controller,
///   公开 3 个 typed Stream getter (`onResponseEvent` / `onDecodedPushEvent` / `onErrorEvent`)。
/// - Caller (Plan-2) 主动订阅这 3 个 typed Stream, 转发到自己的 inbound controller。
/// - Connection 持有的 `_pool` / `_sendBuffer` / `_strategy` 字段保留 (Plan-1 简化 deviation),
///   但 send/subscribe 路径迁入 Caller, 这些字段在 Plan-2 阶段实际为空 — 仅供向后兼容。
///
/// ## 单向依赖 (D-17)
/// Connection 不感知 Caller / Engine 存在；反之由 Engine/Caller 持 Connection 引用并委托。
/// Connection 销毁 → 其 controller close → 订阅者（Engine/Caller 的 StreamSubscription）
/// 收到 done 事件 → 自身清理。
///
/// ## Stream 私有 + 只读 (D-03)
/// 7 个 controller 严格私有；外部仅通过 onXxxEvent getter 读取广播流。
/// Producer (Connection._onIsolateEvent) 与 Consumer (Caller 内部 inbound) 解耦。
class GrpcConnection {
  static final _log = const NebulaLogger('GrpcConnection');

  /// 单次请求最大字节数（5 MB），防止恶意或异常大请求撑爆内存。
  static const int _maxRequestBytes = 5 * 1024 * 1024;

  /// method 名称格式校验：仅允许 `模块/方法`（支持 camelCase）。
  static final RegExp _methodPattern = RegExp(r'^[a-zA-Z_]+/[a-zA-Z_]+$');

  // ── 配置 ──

  String? _host;
  int _port = 9090;

  /// token 读取源：构造时注入（见 [grpcConnectionProvider]），指向 token 持久化层
  /// （TokenManager）。传入的是**回调**而非快照字符串，Connection 在所有使用点实时拉取。
  ///
  /// 与 Engine 层各自持 getToken 回调（D-08），两层独立注入，销毁顺序互不耦合。
  final String? Function() _getToken;

  /// 构造 [GrpcConnection]，注入 token 读取回调。
  ///
  /// [_getToken] 必须是**回调**（`() => TokenManager.getToken()`），而非具体 token 字符串。
  GrpcConnection({required this._getToken});

  // ── 连接状态（生命周期状态机，单一事实源） ──

  /// 连接生命周期状态：[LifecyclePhase] 为文件级私有枚举（见文件顶部定义）。
  ///
  /// "是否补偿" / "是否连上"全部派生自 [LifecyclePhase] 的状态转移，不再有散落的 flag 复位。
  LifecyclePhase _lifecycle = LifecyclePhase.initial;

  // ── Isolate ──

  Isolate? _isolate;
  SendPort? _isolateSendPort;
  ReceivePort? _isolateReceivePort;

  /// 守卫 _startIsolate 整体流程（spawn + 等 SendPort + 发 ConnectCommand），
  /// 防止重入时多个调用抢同一个 ReceivePort。
  bool _startingIsolate = false;

  // ── 子模块（Plan-1 阶段保留在 Connection 内；Plan-2 迁入 GrpcCaller） ──

  final PendingPool _pool = PendingPool();
  late final ReconnectStrategy _strategy = ReconnectStrategy();

  /// 连接未就绪时的请求缓冲队列：未连接（_lifecycle != connected）时 send() 不立即拒绝，
  /// 入队等待，连接恢复后 flush 到 Isolate 侧发送。
  final List<BufferedRequest> _sendBuffer = <BufferedRequest>[];

  /// PendingPool 共享引用 — 供 GrpcCaller.send() 委托期间复用同一实例。
  /// Plan-2 已完成（send 在 Caller），此 getter 为 GrpcCaller 委托桥接，当前架构下必需。
  PendingPool get pool => _pool;

  /// sendBuffer 共享引用 — 供 GrpcCaller.send() 委托期间复用同一列表实例。
  /// Plan-2 已完成（send 在 Caller），此 getter 为 GrpcCaller 委托桥接，当前架构下必需。
  List<BufferedRequest> get sendBuffer => _sendBuffer;

  /// ReconnectStrategy 共享引用 — 供 GrpcCaller.send() 委托期间复用同一实例。
  /// Plan-2 已完成（send 在 Caller），此 getter 为 GrpcCaller 委托桥接，当前架构下必需。
  ReconnectStrategy get strategy => _strategy;

  /// 重连 handler 引用 - 供 GrpcCaller.send() 委托调用 userPokeReconnect。
  /// Plan-2 已完成（send 在 Caller），此 getter 为委托桥接，当前架构下必需。
  GrpcReconnectHandler get reconnectHandler => _reconnectHandler;

  /// 当前 Isolate 句柄 — 供 GrpcCaller.send() 守卫 `_isolate == null` 路径使用。
  Isolate? get isolate => _isolate;

  /// 当前 isolate 的 SendPort — 供 GrpcCaller.send() 守卫
  /// `_isolateSendPort == null` 路径 + sendImmediately 调用使用。
  SendPort? get isolateSendPort => _isolateSendPort;

  // ── 重连 ──

  late final GrpcReconnectHandler _reconnectHandler = GrpcReconnectHandler(
    log: _log,
    strategy: _strategy,
    pool: _pool,
    sendBuffer: _sendBuffer,
    isolate: _isolate,
    isolateSendPort: _isolateSendPort,
    getToken: _getToken,
    host: _host,
    port: _port,
  );

  // ── 连接状态广播 ──

  final StreamController<bool> _connectionStateController =
      StreamController.broadcast();

  /// 详细连接状态事件流（含 type: 'connected' | 'disconnected' | 'error' | 'fatal'）。
  final StreamController<ConnectionStateEvent> _connectionEventController =
      StreamController.broadcast();

  /// 当且仅当本次 `connected` 属于"断连恢复"（此前已建立过连接，且非 hard-reset）
  /// 时发出事件；首次连接与硬重置（switchHost / 登出）不触发。
  final StreamController<ReconnectSuccessEvent> _reconnectEventController =
      StreamController.broadcast();

  /// PONG 事件广播流（用于前台探活 L3 探针等待响应）。
  /// 收到任意 PONG（包括握手 PONG 与业务 PONG）都会触发。
  final StreamController<void> _pongEventController =
      StreamController.broadcast();

  // ── Inbound typed controller (Phase 23 Plan-2, 方案 X) ──
  //
  // Connection 内部 switch 分流 [ResponseEvent] / [DecodedPushEvent] / [ErrorEvent] 后
  // add 到对应 controller。Caller 主动订阅 onXxxEvent 后转发到自己的 inbound controller。
  // Connection 不知道 Caller 存在 — 仅暴露 typed Stream getter (D-17 单向依赖)。

  final StreamController<ResponseEvent> _responseEventController =
      StreamController<ResponseEvent>.broadcast();

  final StreamController<DecodedPushEvent> _decodedPushEventController =
      StreamController<DecodedPushEvent>.broadcast();

  final StreamController<ErrorEvent> _errorEventController =
      StreamController<ErrorEvent>.broadcast();

  // ════════════════════════════════════════════════════════════════
  // 公开属性
  // ════════════════════════════════════════════════════════════════

  Stream<bool> get onConnectionStateChanged =>
      _connectionStateController.stream;

  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventController.stream;

  Stream<ReconnectSuccessEvent> get onReconnectSuccess =>
      _reconnectEventController.stream;

  /// PONG 事件流。
  ///
  /// 每次收到任意 PONG 都会触发（握手 PONG 与业务 PONG 都会 broadcast）。
  /// 主要用于 [ConnectionGuardService] 的 L3 前台探活探针。
  Stream<void> get onPongEvent => _pongEventController.stream;

  // ── Inbound typed Stream getter (Phase 23 Plan-2, 方案 X) ──

  /// [ResponseEvent] 流 — GrpcIsolate 解析 RESPONSE envelope 后通过 ReceivePort
  /// 回传的业务字段。Caller 订阅后用于完成 [PendingPool] 条目。
  Stream<ResponseEvent> get onResponseEvent => _responseEventController.stream;

  /// [DecodedPushEvent] 流 — GrpcIsolate 解析 PUSH envelope 后回传的
  /// `Message.eventType` + `Message.payload` 字节。Caller 订阅后按 eventType
  /// demux 到对应的 `_subscribers[eventType]`。
  Stream<DecodedPushEvent> get onDecodedPushEvent =>
      _decodedPushEventController.stream;

  /// [ErrorEvent] 流 — GrpcIsolate 主动报告的错误（解析失败等）。
  /// Caller 订阅后用于完成 [PendingPool] 条目（带错误码）。
  Stream<ErrorEvent> get onErrorEvent => _errorEventController.stream;

  bool get isConnected => _lifecycle == LifecyclePhase.connected;

  /// 退避预算是否耗尽（D-09: 供 Monitor emit BudgetExceeded）。
  bool get isReconnectBlocked => _strategy.isBlocked;

  /// 当前重试次数（D-09: 供 BudgetExceeded 事件携带）。
  int get currentRetryCount => _strategy.currentRetryCount;

  /// 当前窗口内重试次数（D-09: 供 BudgetExceeded 事件携带）。
  int get hourlyRetryCount => _strategy.hourlyRetryCount;

  /// 当前持有的 token（null 表示未登录）。
  /// 实时从构造时注入的回调拉取（= TokenManager.getToken），
  /// 供 [GrpcCodec] 在调用 send() 前向 metadata 注入 authorization。
  String? get currentToken => _getToken();

  /// 当前连接的 host（null 表示尚未连接）。
  String? get currentHost => _host;

  /// 当前连接的端口（默认 9090）。
  int get currentPort => _port;

  // ════════════════════════════════════════════════════════════════
  // 配置
  // ════════════════════════════════════════════════════════════════

  void configure({required String host, int port = 9090}) {
    _host = host;
    _port = port;
  }

  /// 切换到新的 host/port 并触发 channel 重建。
  ///
  /// 不销毁 Isolate — 复用现有 Isolate，仅通过 ConnectCommand 让
  /// GrpcIsolate._connect() 清理旧 ClientChannel 并用新 host/port 重建。
  /// Token 不受影响，继续复用。
  ///
  /// 此为 fire-and-forget 方法：不等待重连结果。
  /// UI 层可通过 [onConnectionEvent] 监听连接状态。
  void switchHost({required String host, int port = 9090}) {
    _log.info('switchHost: $host:$port (旧=$_host:$_port)');
    _host = host;
    _port = port;
    _reconnectHandler.updateHost(host, port);
    // 硬重置（全新会话）：随后的连接视为"首次连接"，不触发离线补偿。
    forceReconnect(reason: ReconnectReason.hardReset);
  }

  // ════════════════════════════════════════════════════════════════
  // 连接
  // ════════════════════════════════════════════════════════════════

  /// 发起 gRPC 连接。
  ///
  /// [waitConnected] 为 true 时阻塞直到 HTTP/2 ready + PONG 完成，
  /// 确保连接就绪后再运行后续鉴权（checkAuth）。
  Future<void> connect({bool waitConnected = false}) async {
    if (_host == null) throw StateError('GrpcConnection 未配置 host');
    _strategy.reset();
    _log.info(
      'connect() 启动: host=$_host, port=$_port, '
      'token=${_getToken() != null ? "已配置" : "未配置"}, connected=$isConnected',
    );
    await _startIsolate();
    if (waitConnected && !isConnected) {
      _log.info('connect() waitConnected: 等待 connected 或致命事件...');
      final event = await onConnectionEvent
          .firstWhere(
            (e) =>
                e.type == ConnectionStateType.connected ||
                e.type == ConnectionStateType.fatal ||
                e.type == ConnectionStateType.error ||
                e.type == ConnectionStateType.disconnected,
          )
          .timeout(const Duration(seconds: 30));
      _log.info('connect() waitConnected: 收到事件 ${event.type.name}');
      if (event.type == ConnectionStateType.connected) {
        _log.info('connect() waitConnected: 完成');
        return;
      }
      // 仅 fatal 视为不可恢复；error/disconnected 由后台重连处理，
      // 继续等待最终 connected，避免首连失败后上层误判为永久失败。
      if (event.type == ConnectionStateType.fatal) {
        final msg = event.message ?? '连接不可恢复';
        _log.warning('connect() waitConnected: fatal — $msg');
        throw NetworkException(msg);
      }
      _log.info(
        'connect() waitConnected: 收到 ${event.type.name}，继续等待 connected',
      );
    }
  }

  // ════════════════════════════════════════════════════════════════
  // host 管理
  // ════════════════════════════════════════════════════════════════

  static final GrpcHostResolver _defaultHostResolver = GrpcHostResolver();

  GrpcHostResolver get defaultHostResolver => _defaultHostResolver;

  /// 使用 [GrpcHostResolver] 解析 host 并写入配置。
  ///
  /// 若 [_host] 已存在（非空且非空串），跳过解析避免覆盖显式配置。
  void initHostByDefault() {
    if (_host != null && _host!.isNotEmpty) return;
    final addr = _defaultHostResolver.resolve();
    final colon = addr.lastIndexOf(':');
    final host = colon > 0 ? addr.substring(0, colon) : addr;
    final port = colon > 0
        ? int.tryParse(addr.substring(colon + 1)) ?? 9090
        : 9090;
    configure(host: host, port: port);
  }

  // ════════════════════════════════════════════════════════════════
  // 重连
  // ════════════════════════════════════════════════════════════════

  /// 主动重建 ClientChannel（不销毁 isolate），委托 [GrpcReconnectHandler] 执行。
  ///
  /// [reason] 声明本次重建的意图，决定重连成功后是否派发 [ReconnectSuccessEvent]
  /// 触发 [ReconnectCompensationService] 离线补偿：
  /// - [ReconnectReason.recovery]：断网恢复 / 服务端 GOAWAY / 前台恢复 / 手动重试 /
  ///   自动退避——视为恢复，连接成功后触发补偿，重同步离线期间丢失的数据。
  /// - [ReconnectReason.hardReset]：switchHost / 登出吊销——视为硬重置（全新会话），
  ///   随后的 `connected` 被当作"首次连接"（[initial]），**不**触发补偿
  ///   （无离线窗口可言，且避免跨 host 串数据 / 登出后无谓重同步）。
  ///
  /// 意图强制声明（无默认值），新增硬重置路径若忘记传 [ReconnectReason.hardReset]
  /// 会在编译期报错，避免静默跨 host 误补偿。
  void forceReconnect({required ReconnectReason reason}) {
    _markDisconnected(); // 广播 false（connected→dropped；initial/dropped 不动）
    if (reason == ReconnectReason.hardReset) {
      // 硬重置：让随后的连接被当作"首次连接"（initial），不触发离线补偿。
      _lifecycle = LifecyclePhase.initial;
      // 加固：显式排空 handler 持有的 buffer（防御性，_markDisconnected 已触发 Caller drain）。
      _reconnectHandler.drainBuffer('hardReset');
    }
    _reconnectHandler.forceReconnect();
  }

  // ════════════════════════════════════════════════════════════════
  // 通用发送 API（D-15 方案 A, Plan-4 启用真实通用 API 调用方）
  // ════════════════════════════════════════════════════════════════

  /// 通用发送 API（D-15 方案 A）— Plan-1 阶段声明方法签名,
  /// Plan-2 阶段被 GrpcConnection._flushSendBuffer 内部委托调用,
  /// Plan-4 阶段替换专用 PING 路径为通用 API。
  ///
  /// 调用方必须在 _isolateSendPort 非空时调用。Plan-1 阶段保留旧 [SendRequestCommand]
  /// 路径以维持行为兼容;Plan-4 时切换到通用 envelope 包装。
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    assert(
      _isolateSendPort != null,
      'sendImmediately 必须在 _isolateSendPort 非空时调用',
    );
    assert(
      _methodPattern.hasMatch(method),
      'sendImmediately 拒绝非法 method: "$method"',
    );
    assert(
      requestBytes.length <= _maxRequestBytes,
      'sendImmediately 拒绝超大请求: bytes=${requestBytes.length}',
    );
    _isolateSendPort!.send(
      SendRequestCommand(
        requestId: requestId,
        method: method,
        paramsBytes: requestBytes,
        metadata: metadata,
      ),
    );
  }

  /// 业务心跳探活（Phase 26 D-XX 协议切换）。
  ///
  /// 与 [sendImmediately] 的关键区别：
  /// - **走专用 envelope 通道**：本方法发送 `SendPingCommand` → [GrpcIsolate] 写
  ///   `Envelope(direction: Direction.PING, requestId)`，**不**走业务 Dispatcher /
  ///   AuthInterceptor / response 处理；
  /// - **服务端语义**：服务端 [Direction.PING] 会**续保 Presence online TTL**，
  ///   保证客户端"在线"状态不静默过期——`system/ping`（Request/Dispatcher）**不会**续 TTL；
  /// - **响应路径**：服务端 PONG 走 [onPongEvent] 流（不是 Dispatcher 响应），
  ///   [HeartbeatService] 直接订阅 `connection.onPongEvent` 即可。
  ///
  /// **失败静默**：`_isolateSendPort == null` 时跳过（连接未就绪或已 dispose），避免
  /// 打断上层调度——[HeartbeatService] 每 30~60s 重试，无需向调用方报错。
  ///
  /// `system/ping` 保留用于"建流后未登录的预检"或"服务端诊断"等窄场景。
  void sendPing({String? requestId}) {
    final port = _isolateSendPort;
    if (port == null) {
      _log.debug('sendPing: _isolateSendPort 未就绪，跳过');
      return;
    }
    port.send(SendPingCommand(requestId: requestId));
  }

  /// 心跳失败标记 API（D-16）— Plan-4 引入 [HeartbeatFailure] 异常后,
  /// Monitor 检测到 PONG 超时调用本方法触发 fatal 重连路径。
  ///
  /// Plan-1 阶段接受 [AppException] 基类(占位),仅记录日志 + 转发 fatal 事件;
  /// Plan-4 时 HeartbeatFailure 强类型化为 sealed class 内的子类,行为升级。
  void markHeartbeatFailure(HeartbeatFailure failure) {
    _log.warning(
      'markHeartbeatFailure: ${failure.message} (code=${failure.code})',
    );
    if (!_connectionEventController.isClosed) {
      _connectionEventController.add(
        ConnectionStateEvent(
          type: ConnectionStateType.fatal,
          message: failure.message,
        ),
      );
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 销毁（私有：仅 dispose 内部调用）
  // ════════════════════════════════════════════════════════════════

  /// 销毁连接：终止 isolate + 关闭所有订阅。
  ///
  /// ## 复用原则
  /// 本方法**不可逆**——会真正销毁 isolate。正常登出场景应使用 [forceReconnect]
  /// 重建 ClientChannel 而非销毁 isolate。
  ///
  /// 当前唯一调用方是 [dispose]（App 退出），因此设为私有避免误用。
  Future<void> _destroyInternal() async {
    _reconnectHandler.cancelAndReset();
    _strategy.dispose(); // D-04: 清理 connectivity_plus 订阅
    // _cleanupIsolate 内部统一处理 _sendBuffer + PendingPool 清理
    _isolateSendPort?.send(const DisconnectCommand());
    await _cleanupIsolate();
    // 标记断开并广播 false（_markDisconnected 内部已守卫 isClosed，
    // 避免 dispose() 后的 close() 二次调用抛错）。
    _markDisconnected();
  }

  // ════════════════════════════════════════════════════════════════
  // Isolate 管理
  // ════════════════════════════════════════════════════════════════

  Future<void> _startIsolate() async {
    // 守卫重入：connect/forceReconnect/reconnect 三条路径都可能调到这里，
    // _startingIsolate=true 时其他调用直接 return，避免多 ReceivePort 争抢 SendPort
    // _isolate 已存在时也 return，避免 fallback 等路径重复 spawn 导致旧 Isolate 泄漏
    if (_startingIsolate || _isolate != null) return;
    _startingIsolate = true;
    try {
      _log.info(
        '启动 GrpcIsolate: host=$_host, port=$_port, '
        'token=${_getToken() != null ? "已配置 (长度=${_getToken()!.length})" : "未配置"}',
      );

      // 主→子通信：创建主 Isolate 侧 ReceivePort，spawn 时把 sendPort 传给子
      final receivePort = ReceivePort();
      _isolateReceivePort = receivePort;
      _isolate = await Isolate.spawn(grpcIsolateMain, receivePort.sendPort);
      _log.info('Isolate.spawn 完成');

      // ── 复用同一个 ReceivePort 同时承载"握手"和"业务事件" ──
      // 子 isolate 启动后第一帧发的就是自己的 SendPort，握手完成后才会推业务事件。
      // 这里用同一个 listener 区分：
      //   - SendPort 且 completer 未完成 → 握手帧，complete 后 await 退出
      //   - 其他所有事件（ResponseEvent / PushEvent / StateEvent ...）→ 直接转 _onIsolateEvent
      // 关键：判断顺序必须是 `!isCompleted && msg is SendPort`，否则未握手的早期事件
      // 会被误判送进 _onIsolateEvent（此时 _isolateSendPort 还是 null，event 丢失）
      final sendPortCompleter = Completer<SendPort>();
      receivePort.listen((msg) {
        if (!sendPortCompleter.isCompleted && msg is SendPort) {
          sendPortCompleter.complete(msg);
        } else {
          _onIsolateEvent(msg);
        }
      });

      // 阻塞直到子 isolate 握手完成（SendPort 到位），否则后续 send 会丢消息
      _isolateSendPort = await sendPortCompleter.future;
      _reconnectHandler.updateIsolate(_isolate, _isolateSendPort);
      _log.info('收到 isolate 的 SendPort');

      // 首次连接的 token 注入：后续 send() 会自动注入，
      // 但 ConnectCommand 自身不带 token，需要在 spawn 后立即塞一次
      final metadata = <String, String>{};
      final token = _getToken();
      if (token != null) metadata[ApiMethods.authorizationHeader] = token;

      _log.info(
        '发送 ConnectCommand: host=$_host, port=$_port, '
        'metadataKeys=${metadata.keys.toList()}',
      );
      _isolateSendPort!.send(
        ConnectCommand(host: _host!, port: _port, metadata: metadata),
      );
      _log.info('ConnectCommand 已发送（等待 ready + PONG）');
    } catch (e) {
      // spawn / 握手 / send 任何一步失败都回退到未连接态，调度重连下次再试
      _log.error('启动 GrpcIsolate 失败: $e', error: e);
      _markDisconnected();
      // 通知等待方（如 connect(waitConnected: true)）连接失败
      _connectionEventController.add(
        ConnectionStateEvent(type: ConnectionStateType.error, message: '$e'),
      );
      _reconnectHandler.scheduleReconnect();
    } finally {
      // 无论成败都复位守卫，允许下次重试；不影响已 spawn 的 isolate
      _startingIsolate = false;
    }
  }

  // ════════════════════════════════════════════════════════════════
  // Isolate 事件分发
  // ════════════════════════════════════════════════════════════════

  void _onIsolateEvent(dynamic event) {
    switch (event) {
      case ResponseEvent _:
        // Plan-2 方案 X: Connection 不再直接 complete pool, 而是 add 到
        // 自己的 typed controller, 由 Caller 主动订阅后完成自己持有的 _pool。
        // Connection 不知道 Caller 存在 (D-17 单向依赖)。
        if (!_responseEventController.isClosed) {
          _responseEventController.add(event);
        }
      case DecodedPushEvent _:
        // 同上: add 到 typed controller, Caller 订阅后 demux 到 _subscribers。
        if (!_decodedPushEventController.isClosed) {
          _decodedPushEventController.add(event);
        }
      case PongEvent _:
        // PONG 事件广播（用于前台探活 L3 探针）
        if (!_pongEventController.isClosed) {
          _pongEventController.add(null);
        }
      case ConnectionStateEvent e:
        _handleConnectionState(e);
      case ErrorEvent e:
        // 同上: add 到 typed controller, Caller 订阅后 completeError。
        _log.error('GrpcIsolate 错误: ${e.message}');
        if (!_errorEventController.isClosed) {
          _errorEventController.add(e);
        }
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 连接状态处理
  // ════════════════════════════════════════════════════════════════

  /// 标记连接已建立：派生补偿决策并广播 `true`。
  ///
  /// 仅当此前处于 [LifecyclePhase.dropped]（曾连上后掉线）才派生 [ReconnectSuccessEvent]
  /// 触发离线补偿；[LifecyclePhase.initial]（首次连接）/ 已是 [LifecyclePhase.connected]
  /// （重复 connected 事件）不触发。
  void _markConnected() {
    final isRecovery = _lifecycle == LifecyclePhase.dropped;
    _lifecycle = LifecyclePhase.connected;
    _strategy.onConnected(); // 重置退避计数
    if (isRecovery) {
      _reconnectEventController.add(
        // 用 serverClock.now() 记录重连成功时间:补偿服务据此计算
        // 离线时长(配合服务端时间锚点),客户端时间错会算错。
        ReconnectSuccessEvent(reconnectedAt: serverClock.now()),
      );
    }
    if (!_connectionStateController.isClosed) {
      _connectionStateController.add(true);
    }
    _pool.startLateWindow(); // 旧 pending 晚到响应清理窗口
    _flushSendBuffer();
  }

  /// 标记连接断开：更新生命周期并广播 `false`。
  ///
  /// 仅"已连上又掉"（[LifecyclePhase.connected] → [LifecyclePhase.dropped]）才转移状态；
  /// [LifecyclePhase.initial] / [LifecyclePhase.dropped] 下的掉线忽略（状态已是非连接，
  /// 避免重复转移）。
  void _markDisconnected() {
    if (_lifecycle == LifecyclePhase.connected) _lifecycle = LifecyclePhase.dropped;
    if (!_connectionStateController.isClosed) {
      _connectionStateController.add(false);
    }
  }

  void _handleConnectionState(ConnectionStateEvent event) {
    _log.info(
      'Connection 收到连接状态事件: ${event.type.name}'
      '${event.message != null ? " (msg=${event.message})" : ""}',
    );
    _connectionEventController.add(event);

    switch (event.type) {
      case ConnectionStateType.connecting:
        break; // 仅记日志

      case ConnectionStateType.connected:
        _markConnected();

      case ConnectionStateType.disconnected:
      case ConnectionStateType.error:
        _log.warning(
          '连接断开/出错: ${event.type.name}, '
          'message=${event.message}, ${_strategy.detail}',
        );
        _markDisconnected();
        // 流已死，排空 pending 避免傻等 30s
        _pool.drain('连接已断开');
        _reconnectHandler.drainBuffer('连接断开');
        // P0-G2: HTTP/2 GOAWAY (服务端协议层主动断开) 不走宽限期，
        // 服务端明确要断开 → 立即重连，节省 5s 宽限期。
        if (event.isGoAway) {
          _log.info('GOAWAY 触发的 error，跳过 5s 宽限期，立即 forceReconnect');
          forceReconnect(reason: ReconnectReason.recovery);
        } else if (!_strategy.startGrace(_reconnectHandler.scheduleReconnect)) {
          // 已进入宽限期，等待到期
        }

      case ConnectionStateType.fatal:
        _log.error('收到 FATAL 事件: ${event.message}');
        _markDisconnected();
        _reconnectHandler.drainBuffer('致命错误');
        _pool.drain('致命错误');
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 缓冲管理
  // ════════════════════════════════════════════════════════════════

  /// 冲刷连接侧缓冲队列：连接恢复后调用。
  ///
  /// 将 [_sendBuffer] 中的请求通过 Isolate 侧重新发送，
  /// 每个请求注册新 PendingPool 条目。
  ///
  /// cancelToken 仍透传给 [PendingPool.register]：现 PendingPool 的 cancelToken
  /// 回调已改为 complete completer（而非只移除不 complete），
  /// 因此 dispatch 后 cancelToken 触发不会挂起——completer 以
  /// [GrpcErrorCode.requestCancelled] 完成，调用方 `token.isCancelled` 守卫正常拦截。
  /// 缓冲期间已取消的请求跳过 dispatch，避免无意义地发送。
  void _flushSendBuffer() {
    if (_sendBuffer.isEmpty) return;
    if (_isolateSendPort == null) {
      _log.warning('_flushSendBuffer: Isolate 未就绪，排空 buffer');
      _reconnectHandler.drainBuffer('Isolate 未就绪');
      return;
    }
    _log.info('flushSendBuffer: 冲刷 ${_sendBuffer.length} 个缓冲请求');
    while (_sendBuffer.isNotEmpty) {
      final req = _sendBuffer.removeAt(0);

      // 缓冲期间 cancelToken 已取消 → 跳过，不注册不 dispatch。
      if (req.cancelToken?.isCancelled == true) {
        _log.info('flushSendBuffer: 跳过已取消的缓冲请求: ${req.method}');
        continue;
      }

      // 刷新 token（仅当原请求已携带 authorization 时才更新）
      final metadata = <String, String>{...req.metadata};
      final token = _getToken();
      if (token != null &&
          token.isNotEmpty &&
          req.metadata.containsKey(ApiMethods.authorizationHeader)) {
        metadata[ApiMethods.authorizationHeader] = token;
      }

      // 透传 cancelToken:现 PendingPool 的 cancelToken 回调会 complete
      // completer（而非只移除不 complete）,因此 dispatch 后取消不会挂起。
      final requestId = _pool.register(
        req.completer,
        cancelToken: req.cancelToken,
      );
      sendImmediately(
        requestId: requestId,
        method: req.method,
        requestBytes: req.requestBytes,
        metadata: metadata,
      );
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 测试入口
  // ════════════════════════════════════════════════════════════════

  @visibleForTesting
  void handleConnectionStateForTest(ConnectionStateEvent event) {
    assert(kDebugMode, 'handleConnectionStateForTest 仅供测试使用');
    _handleConnectionState(event);
  }

  /// 测试钩子：允许测试从外部注入一个 Isolate 句柄，使断连状态下 send()
  /// 能进入缓冲路径（验证缓冲/排空逻辑），而无需真实启动 gRPC 握手。
  /// spawn 与入口函数由测试文件自行负责，这里仅暴露 [_isolate] 的赋值通道。
  @visibleForTesting
  set testIsolate(Isolate? isolate) => _isolate = isolate;

  // ════════════════════════════════════════════════════════════════
  // 清理
  // ════════════════════════════════════════════════════════════════

  /// 销毁 Isolate 并清理所有关联资源。
  ///
  /// 统一处理：_sendBuffer drain → PendingPool drain → Isolate 销毁。
  /// 调用方无需额外清理 buffer 或 pool。
  Future<void> _cleanupIsolate() async {
    _reconnectHandler.drainBuffer('连接已断开');
    _isolateSendPort = null;
    _isolateReceivePort?.close();
    _isolateReceivePort = null;
    // beforeNextEvent 而非 immediate：让 isolate 有机会处理刚发的 DisconnectCommand，
    // 设置 _disposed=true 阻止残留回调继续 send 到已关闭的 ReceivePort。
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
    _reconnectHandler.updateIsolate(null, null);
    // Isolate 已死，pending 永不会完成 → 排空
    _pool.drain('连接已断开');
  }

  // ════════════════════════════════════════════════════════════════
  // 公开 dispose
  // ════════════════════════════════════════════════════════════════

  /// 销毁连接 + 关闭所有 StreamController。
  Future<void> dispose() async {
    await _destroyInternal();
    _pool.cancelLateWindow();
    await _connectionStateController.close();
    await _connectionEventController.close();
    await _reconnectEventController.close();
    await _pongEventController.close();
    // Phase 23 Plan-2: 关闭 3 个 inbound typed controller (方案 X)。
    // Caller 的 StreamSubscription 在 controller close 后会收到 done 事件并自动清理。
    await _responseEventController.close();
    await _decodedPushEventController.close();
    await _errorEventController.close();
  }
}