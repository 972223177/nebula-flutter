import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../constants/api_methods.dart';
import '../../utils/nebula_logger.dart';
import '../../error/app_exceptions.dart';
import 'grpc_host_resolver.dart';
import 'grpc_isolate.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';
import 'grpc_response.dart';

/// 复用 [GrpcHostResolver] 的单例引用，host 配置统一从 resolver 解析。

/// gRPC 引擎单例。
/// 管理 GrpcIsolate 生命周期、请求-响应匹配、推送分发、重连。
class GrpcEngine {
  static final _log = NebulaLogger('GrpcEngine');
  static final _uuid = const Uuid();

  /// 单次请求最大字节数（5 MB），防止恶意或异常大请求撑爆内存。
  static const int _maxRequestBytes = 5 * 1024 * 1024;

  /// method 名称格式校验：仅允许 `模块/方法`，防止日志注入和路由攻击。
  static final RegExp _methodPattern = RegExp(r'^[a-z_]+/[a-z_]+$');

  String? _host;
  int _port = 9090;
  String? _token;
  bool _connected = false;

  Isolate? _isolate;
  SendPort? _isolateSendPort;
  ReceivePort? _isolateReceivePort;

  /// 守卫 _startIsolate 整体流程（spawn + 等 SendPort + 发 ConnectCommand），
  /// 防止重入时多个调用抢同一个 ReceivePort。
  bool _startingIsolate = false;

  final Map<String, Completer<GrpcResponse>> _pendingRequests = {};

  /// 记录 pending request 的发送时间，用于重连后施加额外超时窗口，
  /// 避免晚到响应无限等待（重连退避最坏 30s，加上服务端处理时间约 1~2s，30s 足够）。
  final Map<String, DateTime> _pendingRequestSentAt = {};

  /// 重连后用于"超时清理" pending request 的定时器句柄。
  Timer? _latePendingTimer;

  /// 等待晚到响应的最大窗口（重连成功后开始计时）。
  static const Duration _lateResponseWindow = Duration(seconds: 30);

  final Map<int, StreamController<List<int>>> _subscribers = {};

  int _retryCount = 0;
  Timer? _reconnectTimer;
  static const int _maxRetriesPerHour = 10;
  final List<DateTime> _retryTimestamps = [];

  /// 连续失败计数：每次重连失败递增；成功连接时清零。
  /// 超过 [_consecutiveFailureFatalThreshold] 后停止自动重连，emit fatal 事件。
  int _consecutiveFailureCount = 0;
  static const int _consecutiveFailureFatalThreshold = 5;

  Timer? _gracePeriodTimer;
  /// 宽限期：合并短时间内的多次断连事件为一次重连，避免重连风暴。
  /// 已从 60s 缩小到 5s —— 排空 pending 后无需长等，重连退避已做风暴保护。
  static const Duration _gracePeriod = Duration(seconds: 5);
  bool _inGracePeriod = false;

  final StreamController<bool> _connectionStateController =
      StreamController.broadcast();

  /// 详细连接状态事件流（含 type: 'connected' | 'disconnected' | 'error' | 'fatal'）。
  /// UI 端应监听此流以获取 'fatal' 等告警信息。
  final StreamController<ConnectionStateEvent> _connectionEventController =
      StreamController.broadcast();

  /// CONN-06 断连补偿触发点：仅在从"重连中"恢复到 connected 时发出事件。
  final StreamController<ReconnectSuccessEvent> _reconnectEventController =
      StreamController.broadcast();

  Stream<bool> get onConnectionStateChanged =>
      _connectionStateController.stream;

  /// 详细连接状态事件流，包含 fatal 等告警。
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventController.stream;

  /// 重连成功事件流。仅在 wasRetrying=true 时触发（首次连接不触发）。
  Stream<ReconnectSuccessEvent> get onReconnectSuccess =>
      _reconnectEventController.stream;

  bool get isConnected => _connected;

  void configure({required String host, int port = 9090, String? token}) {
    _host = host;
    _port = port;
    _token = token;
  }

  /// 仅更新 token（不改变 host/port），供登录后调用。
  void updateToken(String token) => _token = token;

  /// 发起 gRPC 连接。
  ///
  /// [waitConnected] 为 true 时阻塞直到 [_connected] 变为 true
  /// （HTTP/2 ready + PONG 全流程完成），供登录/注册后确保连接就绪再跳转首页。
  Future<void> connect({bool waitConnected = false}) async {
    if (_host == null) throw StateError('GrpcEngine 未配置 host');
    _retryCount = 0;
    _consecutiveFailureCount = 0;
    _retryTimestamps.clear();
    _log.info(
      'connect() 启动: host=$_host, port=$_port, token=${_token != null ? "已配置" : "未配置"}, connected=$_connected, retryCount=0',
    );
    await _startIsolate();
    if (waitConnected && !_connected) {
      _log.info('connect() waitConnected: 等待 connected 或 fatal...');
      final event = await onConnectionEvent.firstWhere(
        (e) => e.type == ConnectionStateType.connected ||
                e.type == ConnectionStateType.fatal,
      );
      if (event.type == ConnectionStateType.fatal) {
        _log.warning('connect() waitConnected: 收到 fatal，连接不可恢复');
        throw NetworkException(event.message ?? '连接失败，请检查后端服务');
      }
      _log.info('connect() waitConnected: 完成, _connected=$_connected');
    }
  }

  /// 发送请求并返回 GrpcResponse。
  ///
  /// 未连接时立即返回错误，同时取消宽限期并立刻触发重连——
  /// 让用户主动操作成为重连触发器，而非干等退避定时器。
  ///
  /// token 由 [configure] 设置后自动注入每请求 metadata，写入
  /// Envelope.Request.metadata["authorization"]，服务端从该字段读取。
  Future<GrpcResponse> send(
    String method,
    List<int> requestBytes, [
    Map<String, String> metadata = const {},
  ]) async {
    // ── 边界校验 ──
    if (!_methodPattern.hasMatch(method)) {
      _log.warning('send() 拒绝非法 method: "$method"');
      return GrpcResponse(code: 1005, message: '非法请求');
    }
    if (requestBytes.length > _maxRequestBytes) {
      _log.warning(
        'send() 拒绝超大请求: method=$method, bytes=${requestBytes.length}',
      );
      return GrpcResponse(
        code: 1005,
        message: '请求过大: ${requestBytes.length} bytes（上限 $_maxRequestBytes）',
      );
    }

    _log.info(
      'send() 入口: method=$method, bytes=${requestBytes.length}, isConnected=$_connected',
    );
    if (!_connected) {
      _log.warning('send() 连接未就绪: method=$method → 立即拒绝并触发重连');
      _cancelGracePeriod();
      _cancelReconnect();
      // 用户主动操作：完整重置退避与限流链路
      _consecutiveFailureCount = 0;
      _retryCount = 0;
      _retryTimestamps.clear();
      _scheduleReconnect();
      return GrpcResponse(code: 1005, message: '连接未就绪，请稍后重试');
    }

    // 将当前 token 注入每请求 metadata → Envelope.Request.metadata["authorization"]
    if (_token != null && _token!.isNotEmpty) {
      metadata = <String, String>{
        ...metadata,
        ApiMethods.authorizationHeader: _token!,
      };
    }

    // Isolate 未就绪时立即拒绝，不加到 pending 避免 30s 超时泄露
    if (_isolateSendPort == null) {
      _log.warning('send() Isolate 未就绪: method=$method');
      return GrpcResponse(code: 1005, message: '连接已断开');
    }

    final requestId = _generateRequestId();
    final completer = Completer<GrpcResponse>();
    _pendingRequests[requestId] = completer;
    _pendingRequestSentAt[requestId] = DateTime.now();

    final timeout = Timer(const Duration(seconds: 30), () {
      if (!completer.isCompleted) {
        _pendingRequests.remove(requestId);
        _pendingRequestSentAt.remove(requestId);
        completer.complete(GrpcResponse(code: 1005, message: '请求超时'));
      }
    });
    completer.future.whenComplete(() => timeout.cancel());

    _isolateSendPort!.send(
      SendRequestCommand(
        requestId: requestId,
        method: method,
        paramsBytes: requestBytes,
        metadata: metadata,
      ),
    );
    _log.info(
      'send() 已注册 pending 并发送到 isolate: requestId=$requestId, method=$method,metadata=$metadata',
    );

    return completer.future;
  }

  /// 订阅推送事件。
  Stream<List<int>> subscribe(int eventType) {
    if (!_subscribers.containsKey(eventType)) {
      _subscribers[eventType] = StreamController<List<int>>.broadcast();
    }
    return _subscribers[eventType]!.stream;
  }

  Future<void> disconnect() async {
    _cancelReconnect();
    _cancelGracePeriod();
    _isolateSendPort?.send(const DisconnectCommand());
    await _cleanupIsolate();
    _connected = false;
    _connectionStateController.add(false);
  }

  // ──────── host 管理 ────────

  /// 默认 host 解析器（单例）。
  static final GrpcHostResolver _defaultHostResolver = GrpcHostResolver();

  /// 默认 host 解析器（供外部覆盖/读取）。
  GrpcHostResolver get defaultHostResolver => _defaultHostResolver;

  /// 使用 [GrpcHostResolver] 解析 host 并写入配置。
  ///
  /// 若 [_host] 已存在（非空且非空串），跳过解析避免覆盖显式配置。
  /// 由 [GrpcHostResolver.resolve] 解析的 URL 形如 `http://host:port`，
  /// 此处仅取 host 部分传给 [configure]（port 走 [configure] 默认值）。
  void initHostByDefault() {
    if (_host != null && _host!.isNotEmpty) {
      // host 已经有了就用显式配置，不再覆盖
      return;
    }
    final url = _defaultHostResolver.resolve();
    // url 形如 http://host:port；提取 host 部分
    final uri = Uri.parse(url);
    configure(host: uri.host);
  }

  // ──────── Isolate 管理 ────────

  Future<void> _startIsolate() async {
    if (_startingIsolate) return;
    _startingIsolate = true;
    try {
      _log.info(
        '启动 GrpcIsolate: host=$_host, port=$_port, token=${_token != null ? "已配置 (长度=${_token!.length})" : "未配置"}',
      );

      final receivePort = ReceivePort();
      _isolateReceivePort = receivePort;
      _isolate = await Isolate.spawn(grpcIsolateMain, receivePort.sendPort);
      _log.info('Isolate.spawn 完成, isolate=$_isolate');

      // 用 Completer + listen 替代 .first + .listen，避免单订阅流被重复监听
      final sendPortCompleter = Completer<SendPort>();
      receivePort.listen((msg) {
        if (!sendPortCompleter.isCompleted && msg is SendPort) {
          sendPortCompleter.complete(msg);
        } else {
          _onIsolateEvent(msg);
        }
      });

      _isolateSendPort = await sendPortCompleter.future;
      _log.info('收到 isolate 的 SendPort');

      final metadata = <String, String>{};
      if (_token != null) metadata[ApiMethods.authorizationHeader] = _token!;

      _log.info(
        '发送 ConnectCommand 到 isolate: host=$_host, port=$_port, metadataKeys=${metadata.keys.toList()}',
      );
      _isolateSendPort!.send(
        ConnectCommand(host: _host!, port: _port, metadata: metadata),
      );
      _log.info('ConnectCommand 已发送，等待 isolate 处理（发 PING → 等 PONG）');
    } catch (e) {
      _log.error('启动 GrpcIsolate 失败: $e', error: e);
      _connected = false;
      _connectionStateController.add(false);
      _scheduleReconnect();
    } finally {
      _startingIsolate = false;
    }
  }

  void _onIsolateEvent(dynamic event) {
    switch (event) {
      case DecodedResponseEvent e:
        _handleResponse(e);
      case DecodedPushEvent e:
        _handlePush(e);
      case PongEvent _:
        break;
      case ConnectionStateEvent e:
        _handleConnectionState(e);
      case ErrorEvent e:
        _log.error('GrpcIsolate 错误: ${e.message}');
        if (e.requestId != null) {
          _pendingRequests[e.requestId]?.complete(
            GrpcResponse(code: 1005, message: e.message),
          );
          _pendingRequests.remove(e.requestId);
          _pendingRequestSentAt.remove(e.requestId);
        }
    }
  }

  void _handleResponse(DecodedResponseEvent event) {
    var requestId = event.requestId;

    // 服务端可能未回传 requestId（已知 bug：服务端 Envelope 不镜像 requestId）。
    // 此时按 FIFO 取最旧的 pending 请求进行匹配。
    if (requestId.isEmpty && _pendingRequests.isNotEmpty) {
      requestId = _pendingRequests.keys.first;
      _log.info('服务端未回传 requestId → 按 FIFO 匹配: $requestId');
    }

    final completer = _pendingRequests.remove(requestId);
    _pendingRequestSentAt.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(
        GrpcResponse(
          code: event.code,
          message: event.message,
          resultBytes: event.resultBytes.isEmpty ? null : event.resultBytes,
        ),
      );
    } else if (completer == null) {
      _log.warning('收到晚到响应: requestId=${event.requestId}');
    }
  }

  void _handlePush(DecodedPushEvent event) {
    final controller = _subscribers[event.eventType];
    if (controller != null && !controller.isClosed) {
      controller.add(event.data);
    }
  }

  /// 处理来自 GrpcIsolate 的连接状态事件。
  ///
  /// 仅供测试注入状态用，调用方仍为 [_onIsolateEvent] 内部调度。
  @visibleForTesting
  void handleConnectionStateForTest(ConnectionStateEvent event) {
    assert(kDebugMode, 'handleConnectionStateForTest 仅供测试使用，生产环境禁止调用');
    _handleConnectionState(event);
  }

  void _handleConnectionState(ConnectionStateEvent event) {
    _log.info(
      'Engine 收到连接状态事件: ${event.type.name}${event.message != null ? " (msg=${event.message})" : ""}',
    );
    _connectionEventController.add(event);
    switch (event.type) {
      case ConnectionStateType.connecting:
        // 连接中状态仅记日志，不改变任何状态
        break;
      case ConnectionStateType.connected:
        // 仅在确实是从未连接/重连状态恢复时才清零重试计数，
        // 避免被误判的 early connected 清零（参见 GrpcIsolate._connect 注释）。
        final wasRetrying = _retryCount > 0;
        _connected = true;
        if (wasRetrying) {
          _log.info('重连成功，清零重试计数 (was=$_retryCount)');
          _retryCount = 0;
          _retryTimestamps.clear();
          _consecutiveFailureCount = 0;
          // CONN-06 断连补偿触发点：仅重连成功时通知上层执行 5 步同步
          _reconnectEventController.add(
            ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
          );
        } else {
          _log.info('首次连接成功（不重置重试计数）');
        }
        _cancelGracePeriod();
        _connectionStateController.add(true);
        // 重连成功后，给仍 pending 的 requests 设置晚到响应最大等待窗口：
        // 超时未到响应则强制 complete 错误 + 清理，避免内存泄漏。
        _scheduleLatePendingTimeout();
      case ConnectionStateType.disconnected:
      case ConnectionStateType.error:
        _log.warning('连接断开/出错: ${event.type.name}, message=${event.message}');
        _log.warning(
          '  当前状态: connected=$_connected, inGracePeriod=$_inGracePeriod, retryCount=$_retryCount, consecutiveFailureCount=$_consecutiveFailureCount',
        );
        _connected = false;
        _connectionStateController.add(false);
        // 流已死，pending 请求不会再收到响应，立即完成避免 30s 超时悬空
        final drainCount = _pendingRequests.length;
        for (final c in _pendingRequests.values) {
          if (!c.isCompleted) {
            c.complete(const GrpcResponse(code: 1005, message: '连接已断开'));
          }
        }
        _pendingRequests.clear();
        _pendingRequestSentAt.clear();
        _latePendingTimer?.cancel();
        _latePendingTimer = null;
        _log.info('连接断开，排空 $drainCount 个 pending 请求');
        if (!_inGracePeriod) {
          _log.info('未在宽限期 → 启动 ${_gracePeriod.inSeconds}s 宽限期（期间不会重连）');
          _startGracePeriod();
        } else {
          _log.info('已在宽限期内 → 直接调度重连');
          _scheduleReconnect();
        }
      case ConnectionStateType.fatal:
        // fatal 由 _scheduleReconnect 自行处理；这里只确保 bool 状态为 false
        _log.error('收到 FATAL 事件: ${event.message}');
        _connected = false;
        _connectionStateController.add(false);
    }
  }

  /// 重连成功后启动一次性定时器，到期清理仍未响应的 pending requests。
  /// 窗口大小 = [_lateResponseWindow]（30s），覆盖最坏重连退避（30s）+ 服务端处理。
  void _scheduleLatePendingTimeout() {
    _latePendingTimer?.cancel();
    if (_pendingRequests.isEmpty) return;
    _latePendingTimer = Timer(_lateResponseWindow, () {
      _latePendingTimer = null;
      final now = DateTime.now();
      final expired = <String>[];
      _pendingRequestSentAt.forEach((id, sentAt) {
        if (now.difference(sentAt) >= _lateResponseWindow) expired.add(id);
      });
      for (final id in expired) {
        final completer = _pendingRequests.remove(id);
        _pendingRequestSentAt.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(GrpcResponse(code: 1005, message: '重连后未在窗口内收到响应'));
        }
      }
    });
  }

  // ──────── 重连 ────────

  /// 强制立即重连：取消宽限期和退避定时器，重置计次，复用现有 isolate
  /// 发送 ConnectCommand 重建 ClientChannel + 双向流。
  ///
  /// 用于登出/登录切换时主动丢弃旧 session 关联的 gRPC 流，
  /// 避免下次请求跑在已吊销的 session 上被服务端 DISCONNECT 拒绝。
  ///
  /// 两次关键操作防止 pending 悬空：
  /// 1. 置 _connected=false → 新 send() 立即返回 1005
  /// 2. 排空 pending → 已发往旧流的请求不悬空等超时
  void forceReconnect() {
    _cancelGracePeriod();
    _cancelReconnect();
    _consecutiveFailureCount = 0;
    _retryCount = 0;
    _retryTimestamps.clear();

    // 置 false → 任何新的 send() 立即返回 1005，不再发往即将销毁的旧流
    _connected = false;
    _connectionStateController.add(false);

    // 排空 pending：旧流即将被 _connect() 的 _cleanupConnection 清理，
    // 这些请求不会再收到响应，直接完成避免 30s 超时悬空
    final drainCount = _pendingRequests.length;
    for (final c in _pendingRequests.values) {
      if (!c.isCompleted) {
        c.complete(const GrpcResponse(code: 1005, message: '连接已重置，请重试'));
      }
    }
    _pendingRequests.clear();
    _pendingRequestSentAt.clear();
    _latePendingTimer?.cancel();
    _latePendingTimer = null;

    _log.info('forceReconnect: 排空 $drainCount 个 pending，发起重连');
    _reconnect();
  }

  void _scheduleReconnect() {
    if (_reconnectTimer != null) {
      _log.info('重连定时器已在运行，跳过本次调度');
      return;
    }
    // 若 isolate 已被销毁（disconnect/dispose），则不发起重连
    if (_isolate == null || _isolateSendPort == null) {
      _log.warning('isolate 已销毁，跳过重连');
      return;
    }
    final now = DateTime.now();
    _retryTimestamps.removeWhere((ts) => now.difference(ts).inMinutes >= 60);
    if (_retryTimestamps.length >= _maxRetriesPerHour) {
      _log.error('已达每小时最多重连次数（$_maxRetriesPerHour），停止调度');
      return;
    }

    // 连续失败超过阈值，停止自动重连，发出 fatal 事件，交给用户/UI 决策
    if (_consecutiveFailureCount >= _consecutiveFailureFatalThreshold) {
      _log.error(
        '连续重连失败 $_consecutiveFailureCount 次（阈值=$_consecutiveFailureFatalThreshold），停止自动重连',
      );
      _connectionEventController.add(
        ConnectionStateEvent(
          type: ConnectionStateType.fatal,
          message: '连续重连失败 $_consecutiveFailureCount 次，请检查网络或后端服务',
        ),
      );
      _connectionStateController.add(false);
      return;
    }

    final delaySeconds = _backoff(_retryCount);
    _log.info(
      '调度重连: 第 ${_retryCount + 1} 次, 延迟 ${delaySeconds}s, consecutiveFailureCount=$_consecutiveFailureCount, 过去 1 小时已重试 ${_retryTimestamps.length} 次',
    );
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      _reconnectTimer = null;
      _retryCount++;
      _retryTimestamps.add(DateTime.now());
      _consecutiveFailureCount++;
      _log.info('发起第 $_retryCount 次重连');
      _reconnect();
    });
  }

  /// 复用现有 isolate 重新连接 gRPC：仅发新 ConnectCommand，
  /// 由 GrpcIsolate._connect() 清理旧 ClientChannel 并重建双向流。
  void _reconnect() {
    if (_isolate == null || _isolateSendPort == null) {
      _log.warning('_reconnect: isolate 已销毁，跳过');
      return;
    }
    final metadata = <String, String>{};
    if (_token != null) metadata[ApiMethods.authorizationHeader] = _token!;
    _log.info('发送 ConnectCommand 到 isolate: host=$_host, port=$_port');
    _isolateSendPort!.send(
      ConnectCommand(host: _host!, port: _port, metadata: metadata),
    );
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _log.info('重连定时器已取消');
  }

  int _backoff(int n) => (1 << n).clamp(1, 30);

  void _startGracePeriod() {
    _inGracePeriod = true;
    _log.info(
      '启动 ${_gracePeriod.inSeconds}s 宽限期（_inGracePeriod=true），到期后若仍未连接则调度重连',
    );
    _gracePeriodTimer = Timer(_gracePeriod, () {
      _inGracePeriod = false;
      _log.info(
        '宽限期到期: connected=$_connected → ${_connected ? "已连接，不重连" : "未连接，调度重连"}',
      );
      if (!_connected) _scheduleReconnect();
    });
  }

  void _cancelGracePeriod() {
    _gracePeriodTimer?.cancel();
    _gracePeriodTimer = null;
    _inGracePeriod = false;
  }

  Future<void> _cleanupIsolate() async {
    _isolateSendPort = null;
    if (_isolateReceivePort != null) {
      _isolateReceivePort!.close();
    }
    _isolateReceivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _latePendingTimer?.cancel();
    _latePendingTimer = null;

    // 故意断开（非自动重连）：旧 Isolate 已死，pending Completer 永不会完成。
    // 与其泄漏，不如显式结束，让调用方明确知道请求失败。
    for (final c in _pendingRequests.values) {
      if (!c.isCompleted) c.complete(GrpcResponse(code: 1005, message: '连接已断开'));
    }
    _pendingRequests.clear();
    _pendingRequestSentAt.clear();
  }

  String _generateRequestId() => _uuid.v4();

  Future<void> dispose() async {
    // 顺序：先显式 cancel timer，避免 dispose 后 timer 仍触发回调；
    // 再 await disconnect() 等待内部 controller.add 完成；
    // 最后 close controllers（必须 await disconnect 完成，否则 add 在 close 之后触发会抛 "Cannot add new events"）。
    _cancelReconnect();
    _cancelGracePeriod();
    await disconnect();
    for (final c in _subscribers.values) {
      unawaited(c.close());
    }
    _subscribers.clear();
    unawaited(_connectionStateController.close());
    unawaited(_connectionEventController.close());
    unawaited(_reconnectEventController.close());
  }
}
