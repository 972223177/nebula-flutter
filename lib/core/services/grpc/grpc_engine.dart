import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../constants/api_methods.dart';
import '../../error/app_exceptions.dart';
import '../../utils/nebula_logger.dart';
import '../server_clock.dart';
import 'buffered_request.dart';
import 'cancel_token.dart';
import 'grpc_error_code.dart';
import 'grpc_host_resolver.dart';
import 'grpc_isolate.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';
import 'grpc_reconnect_handler.dart';
import 'grpc_response.dart';
import 'pending_pool.dart';
import 'reconnect_strategy.dart';

/// 复用 [GrpcHostResolver] 的单例引用，host 配置统一从 resolver 解析。

/// gRPC 引擎单例。
///
/// ## 三层架构
/// ```
/// GrpcCodec（序列化）→ GrpcEngine（编排）→ GrpcIsolate（网络）
///                      ├── PendingPool       （请求生命周期）
///                      └── ReconnectStrategy （重连策略）
/// ```
///
/// 职责：Isolate 生命周期 + 请求-响应匹配 + 推送分发 + 连接状态广播。
/// 重连策略委托给 [ReconnectStrategy]，pending 管理委托给 [PendingPool]。
class GrpcEngine {
  static final _log = const NebulaLogger('GrpcEngine');

  /// 单次请求最大字节数（5 MB），防止恶意或异常大请求撑爆内存。
  static const int _maxRequestBytes = 5 * 1024 * 1024;

  /// method 名称格式校验：仅允许 `模块/方法`（支持 camelCase），防止日志注入和路由攻击。
  static final RegExp _methodPattern = RegExp(r'^[a-zA-Z_]+/[a-zA-Z_]+$');

  // ── 配置 ──

  String? _host;
  int _port = 9090;

  /// token 读取源：构造时注入（见 [grpcEngineProvider]），指向 token 持久化层
  /// （TokenManager）。传入的是**回调**而非快照字符串，engine 在所有使用点实时拉取，
  /// 保证 token 刷新后立即可见。
  ///
  /// Engine 自身**不保存 token 副本**——任何需要 token 的时刻（发送 / 建链 ConnectCommand
  /// / 缓冲冲刷）都实时向源头拉取。这样从设计上杜绝"engine 副本 stale"的双源不一致问题：
  /// 刷新链路往 TokenManager 写新 token 后，engine 下一次读取自然就是最新值，无需任何
  /// 主动 push（旧的 [updateToken] 散落在 TokenService 各处，正是这类脱节的根因）。
  final String? Function() _getToken;

  /// 构造 [GrpcEngine]，注入 token 读取回调。
  ///
  /// [_getToken] 必须是**回调**（`() => TokenManager.getToken()`），而非具体 token 字符串，
  /// 以保证后续刷新 token 后被实时读取到。注入发生在 [connect] 之前，
  /// 确保首连 [ConnectCommand] 握手即携带凭证，避免依赖 [GrpcCodec] Provider
  /// 副作用导致的"先 connect 后注入"时序错位。
  GrpcEngine({required this._getToken});

  // ── 连接状态 ──

  bool _connected = false;

  // ── Isolate ──

  Isolate? _isolate;
  SendPort? _isolateSendPort;
  ReceivePort? _isolateReceivePort;

  /// 守卫 _startIsolate 整体流程（spawn + 等 SendPort + 发 ConnectCommand），
  /// 防止重入时多个调用抢同一个 ReceivePort。
  bool _startingIsolate = false;

  // ── 子模块 ──

  final _pool = PendingPool();
  final _strategy = ReconnectStrategy();

  late final _reconnectHandler = GrpcReconnectHandler(
    log: GrpcEngine._log,
    strategy: _strategy,
    pool: _pool,
    sendBuffer: _sendBuffer,
    isolate: _isolate,
    isolateSendPort: _isolateSendPort,
    getToken: _getToken,
    host: _host,
    port: _port,
  );

  /// 连接未就绪时的请求缓冲队列：_connected=false 时 send() 不立即拒绝，
  /// 入队等待，连接恢复后 flush 到 Isolate 侧发送。
  final _sendBuffer = <BufferedRequest>[];

  // ── 订阅 ──

  final Map<int, StreamController<List<int>>> _subscribers = {};

  // ── 连接状态广播 ──

  final StreamController<bool> _connectionStateController =
      StreamController.broadcast();

  /// 详细连接状态事件流（含 type: 'connected' | 'disconnected' | 'error' | 'fatal'）。
  final StreamController<ConnectionStateEvent> _connectionEventController =
      StreamController.broadcast();

  /// 仅在从"重连中"恢复到 connected 时发出事件（首次连接不触发）。
  final StreamController<ReconnectSuccessEvent> _reconnectEventController =
      StreamController.broadcast();

  /// PONG 事件广播流（用于前台探活 L3 探针等待响应）。
  /// 收到任意 PONG（包括握手 PONG 与业务 PONG）都会触发。
  final StreamController<void> _pongEventController =
      StreamController.broadcast();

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

  bool get isConnected => _connected;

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
    forceReconnect();
  }

  // ════════════════════════════════════════════════════════════════
  // 连接
  // ════════════════════════════════════════════════════════════════

  /// 发起 gRPC 连接。
  ///
  /// [waitConnected] 为 true 时阻塞直到 HTTP/2 ready + PONG 完成，
  /// 确保连接就绪后再运行后续鉴权（checkAuth）。
  Future<void> connect({bool waitConnected = false}) async {
    if (_host == null) throw StateError('GrpcEngine 未配置 host');
    _strategy.reset();
    _log.info(
      'connect() 启动: host=$_host, port=$_port, '
      'token=${_getToken() != null ? "已配置" : "未配置"}, connected=$_connected',
    );
    await _startIsolate();
    if (waitConnected && !_connected) {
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
  // 发送
  // ════════════════════════════════════════════════════════════════

  /// 发送请求并返回 GrpcResponse。
  ///
  /// 未连接时缓冲请求并触发重连。
  /// 用户主动操作会重置退避链路。
  /// 仅当 metadata 已包含 `authorization` 时才刷新为最新 token。
  /// 注：authorization 由 [GrpcCodec] 在调用本方法前注入，Engine 只负责刷新。
  Future<GrpcResponse> send(
    String method,
    List<int> requestBytes, {
    Map<String, String> metadata = const {},
    CancelToken? cancelToken,
  }) async {
    // ── 边界校验 ──
    if (!_methodPattern.hasMatch(method)) {
      _log.warning('send() 拒绝非法 method: "$method"');
      return const GrpcResponse(
        code: GrpcErrorCode.invalidRequest,
        message: '非法请求',
      );
    }
    if (requestBytes.length > _maxRequestBytes) {
      _log.warning(
        'send() 拒绝超大请求: method=$method, bytes=${requestBytes.length}',
      );
      return GrpcResponse(
        code: GrpcErrorCode.requestTooLarge,
        message: '请求过大: ${requestBytes.length} bytes（上限 $_maxRequestBytes）',
      );
    }

    // ── 未连接 → 缓冲请求 + 触发重连 ──
    if (!_connected) {
      // Isolate 未启动，缓冲请求无处可去（会永久挂起），直接返回错误。
      if (_isolate == null) {
        return const GrpcResponse(
          code: GrpcErrorCode.internalError,
          message: '连接未初始化',
        );
      }
      _log.warning('send() 连接未就绪: method=$method → 缓冲等待');
      _reconnectHandler.cancelReconnect();
      _strategy.reset(); // 用户主动操作：完整重置退避
      _reconnectHandler.scheduleReconnect();

      final completer = Completer<GrpcResponse>();

      // 挂载取消回调：cancel 时不 complete（与 PendingPool 行为一致），
      // 仅从 _sendBuffer 移除，让 completer 永远 pending。
      if (cancelToken != null) {
        cancelToken.whenCancel
            .then((_) {
              _sendBuffer.removeWhere((r) => r.completer == completer);
            })
            .catchError((Object e, StackTrace st) {
              _log.error(
                'send() buffer cancel 回调异常: $e',
                error: e,
                stackTrace: st,
              );
            });
      }

      _sendBuffer.add(
        BufferedRequest(
          completer: completer,
          method: method,
          requestBytes: requestBytes,
          metadata: metadata,
          cancelToken: cancelToken,
        ),
      );
      return completer.future;
    }
    // ── 刷新 token（仅当上层已注入 authorization 时才更新为最新） ──
    // authorization 的首次注入由 GrpcCodec 负责完成，Engine 不主动添加。
    final hasToken =
        metadata[ApiMethods.authorizationHeader]?.isNotEmpty == true;
    final token = _getToken();
    if (token != null && token.isNotEmpty && hasToken) {
      metadata = <String, String>{
        ...metadata,
        ApiMethods.authorizationHeader: token,
      };
    }

    // ── Isolate 未就绪 → 立即拒绝 ──
    if (_isolateSendPort == null) {
      _log.warning('send() Isolate 未就绪: method=$method');
      return const GrpcResponse(
        code: GrpcErrorCode.internalError,
        message: '连接已断开',
      );
    }

    // ── 注册 pending + 30s 超时 ──
    final completer = Completer<GrpcResponse>();
    final requestId = _pool.register(completer, cancelToken: cancelToken);

    _dispatchToIsolate(
      requestId: requestId,
      method: method,
      requestBytes: requestBytes,
      metadata: metadata,
    );

    return completer.future;
  }

  /// 向 Isolate 发送 SendRequestCommand（统一日志 + 发送入口）。
  ///
  /// 正常发送路径（send）和 buffer flush 路径(_flushSendBuffer)共用此方法。
  /// 调用方必须在 _isolateSendPort 非空时调用。
  void _dispatchToIsolate({
    required String requestId,
    required String method,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    assert(
      _isolateSendPort != null,
      '_dispatchToIsolate 必须在 _isolateSendPort 非空时调用',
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

  // ════════════════════════════════════════════════════════════════
  // 推送订阅
  // ════════════════════════════════════════════════════════════════

  /// 订阅推送事件。
  Stream<List<int>> subscribe(int eventType) {
    if (!_subscribers.containsKey(eventType)) {
      _subscribers[eventType] = StreamController<List<int>>.broadcast();
    }
    return _subscribers[eventType]!.stream;
  }

  // ════════════════════════════════════════════════════════════════
  // 销毁（私有：仅 dispose 内部调用）
  // ════════════════════════════════════════════════════════════════

  /// 销毁引擎：终止 isolate + 关闭所有订阅。
  ///
  /// ## 复用原则
  /// 本方法**不可逆**——会真正销毁 isolate。正常登出场景应使用 [forceReconnect]
  /// 重建 ClientChannel 而非销毁 isolate。
  ///
  /// 当前唯一调用方是 [dispose]（App 退出），因此设为私有避免误用。
  Future<void> _destroyInternal() async {
    _reconnectHandler.cancelAndReset();
    // _cleanupIsolate 内部统一处理 _sendBuffer + PendingPool 清理
    _isolateSendPort?.send(const DisconnectCommand());
    await _cleanupIsolate();
    _connected = false;
    // 可能已被 dispose() 后的 close() 关闭（如测试 tearDown 二次调用），需守卫
    if (!_connectionStateController.isClosed) {
      _connectionStateController.add(false);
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
      _connected = false;
      _connectionStateController.add(false);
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
      case DecodedResponseEvent e:
        _pool.complete(
          e.requestId,
          GrpcResponse(
            code: e.code,
            message: e.message,
            resultBytes: e.resultBytes.isEmpty ? null : e.resultBytes,
          ),
        );
      case DecodedPushEvent e:
        final controller = _subscribers[e.eventType];
        if (controller != null && !controller.isClosed) {
          controller.add(e.data);
        }
      case PongEvent _:
        // PONG 事件广播（用于前台探活 L3 探针）
        // 旧实现: 直接 break 丢弃,导致 PING/PONG 形同单向发包。
        // 新实现: 触发 onPongEvent 流,ConnectionGuardService 等订阅者据此判断活性。
        if (!_pongEventController.isClosed) {
          _pongEventController.add(null);
        }
      case ConnectionStateEvent e:
        _handleConnectionState(e);
      case ErrorEvent e:
        _log.error('GrpcIsolate 错误: ${e.message}');
        _pool.completeError(e.requestId ?? '', e.message);
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 连接状态处理
  // ════════════════════════════════════════════════════════════════

  void _handleConnectionState(ConnectionStateEvent event) {
    _log.info(
      'Engine 收到连接状态事件: ${event.type.name}'
      '${event.message != null ? " (msg=${event.message})" : ""}',
    );
    _connectionEventController.add(event);

    switch (event.type) {
      case ConnectionStateType.connecting:
        break; // 仅记日志

      case ConnectionStateType.connected:
        final wasRetrying = _strategy.wasRetrying;
        _connected = true;
        _strategy.onConnected(); // wasRetrying 时清零计数
        if (wasRetrying) {
          _reconnectEventController.add(
            // 用 serverClock.now() 记录重连成功时间:补偿服务据此计算
            // 离线时长(配合服务端时间锚点),客户端时间错会算错。
            ReconnectSuccessEvent(reconnectedAt: serverClock.now()),
          );
        }
        _connectionStateController.add(true);
        _pool.startLateWindow(); // 旧 pending 晚到响应清理窗口
        _flushSendBuffer();

      case ConnectionStateType.disconnected:
      case ConnectionStateType.error:
        _log.warning(
          '连接断开/出错: ${event.type.name}, '
          'message=${event.message}, ${_strategy.detail}',
        );
        _connected = false;
        _connectionStateController.add(false);
        // 流已死，排空 pending 避免傻等 30s
        _pool.drain('连接已断开');
        _reconnectHandler.drainBuffer('连接断开');
        // 宽限期合并短时间断连
        if (!_strategy.startGrace(_reconnectHandler.scheduleReconnect)) {
          // 已进入宽限期，等待到期
        }

      case ConnectionStateType.fatal:
        _log.error('收到 FATAL 事件: ${event.message}');
        _connected = false;
        _connectionStateController.add(false);
        _reconnectHandler.drainBuffer('致命错误');
        _pool.drain('致命错误');
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 缓冲管理
  // ════════════════════════════════════════════════════════════════

  /// 冲刷引擎侧缓冲队列：连接恢复后调用。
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
      _dispatchToIsolate(
        requestId: requestId,
        method: req.method,
        requestBytes: req.requestBytes,
        metadata: metadata,
      );
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 重连
  // ════════════════════════════════════════════════════════════════

  /// 登出/吊销 session 后主动丢弃旧流并重连。
  ///
  /// 不销毁 isolate —— 仅重建 ClientChannel。
  /// 委托 [GrpcReconnectHandler] 执行实际重连操作。
  void forceReconnect() {
    _connected = false;
    _connectionStateController.add(false);
    _reconnectHandler.forceReconnect();
  }

  /// 主动发一次业务 PING(用于前台探活 L3)。
  ///
  /// 委托 isolate 走 [SendPingCommand] 路径,isolate 内部守卫仅在 established
  /// 态时调用 `HeartbeatController.probe()`。其他态时调用本方法会被 isolate 静默忽略。
  ///
  /// 调用方应配合 [onPongEvent] 流使用:
  /// ```dart
  /// final pongFuture = engine.onPongEvent.first.timeout(Duration(seconds: 5));
  /// engine.sendPingForProbe();
  /// await pongFuture; // 5s 内无 PONG 则超时,调用方应走 forceReconnect
  /// ```
  void sendPingForProbe() {
    final port = _isolateSendPort;
    if (port == null) {
      _log.warning('sendPingForProbe: Isolate 未就绪, 探活跳过');
      return;
    }
    port.send(const SendPingCommand());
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

  Future<void> dispose() async {
    await _destroyInternal();
    for (final c in _subscribers.values) {
      unawaited(c.close());
    }
    _subscribers.clear();
    _pool.cancelLateWindow();
    await _connectionStateController.close();
    await _connectionEventController.close();
    await _reconnectEventController.close();
    await _pongEventController.close();
  }
}
