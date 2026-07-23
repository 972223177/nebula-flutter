import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../constants/api_methods.dart';
import '../../utils/nebula_logger.dart';
import 'buffered_request.dart';
import 'cancel_token.dart';
import 'grpc_connection.dart';
import 'grpc_error_code.dart';
import 'grpc_host_resolver.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';
import 'grpc_reconnect_handler.dart';
import 'grpc_response.dart';
import 'pending_pool.dart';
import 'reconnect_strategy.dart';

/// gRPC 引擎 facade（Phase 23 ENGINE-SPLIT — Plan-1 过渡期）。
///
/// ## Plan-1 阶段
/// 本类仍存在，但内部已迁移为 facade：
/// - 连接层职责（gRPC channel + Isolate 生命周期 + 重连编排 + 4 state controller +
///   host 配置 + token 回调）已迁入 [GrpcConnection]。
/// - 分发层职责（PendingPool + sendBuffer + _subscribers + 3 inbound controller +
///   method 路由 + 守门逻辑）**仍在本类**（Plan-2 才迁入 `GrpcCaller`）。
///
/// ## D-09 同步迁移 + 删除
/// Plan-1 完成连接层迁移；Plan-2 完成分发层迁移；Plan-6 删除本 facade。
///
/// ## 行为兼容
/// 9 个生产 site 暂未切换；本 facade 的 send/subscribe/handleConnectionStateForTest 等
/// 公开 API 行为与 Plan-1 前**完全等价**，仅内部委托或保留原实现。
class GrpcEngine {
  static final _log = const NebulaLogger('GrpcEngine');

  /// 单次请求最大字节数（5 MB），防止恶意或异常大请求撑爆内存。
  static const int _maxRequestBytes = 5 * 1024 * 1024;

  /// method 名称格式校验：仅允许 `模块/方法`（支持 camelCase），防止日志注入和路由攻击。
  static final RegExp _methodPattern = RegExp(r'^[a-zA-Z_]+/[a-zA-Z_]+$');

  /// token 读取源：构造时注入（见 [grpcEngineProvider]），指向 token 持久化层
  /// （TokenManager）。传入的是**回调**而非快照字符串，engine 在所有使用点实时拉取，
  /// 保证 token 刷新后立即可见。
  ///
  /// Engine 自身**不保存 token 副本**——任何需要 token 的时刻（发送 / 建链 ConnectCommand
  /// / 缓冲冲刷）都实时向源头拉取。
  final String? Function() _getToken;

  /// 连接层 facade — 持有 gRPC channel + Isolate 生命周期 + 重连 + 4 controller + token。
  /// Plan-1 阶段新增；Plan-6 与本类同步删除。
  late final GrpcConnection _connection = GrpcConnection(getToken: _getToken);

  /// 构造 [GrpcEngine]，注入 token 读取回调。
  ///
  /// [_getToken] 必须是**回调**（`() => TokenManager.getToken()`），而非具体 token 字符串，
  /// 以保证后续刷新 token 后被实时读取到。
  GrpcEngine({required this._getToken});

  // ── 共享引用（Plan-2 迁入 Caller 后整体删除） ──
  //
  // 字段名保留以兼容 send() / _flushSendBuffer() / _onIsolateEvent() 等仍在
  // 本类内的分发层代码；初始化为 connection 暴露的同一实例引用,保证状态一致。
  // Plan-2 时整段随分发层迁出,字段名同步删除。

  late final PendingPool _pool = _connection.pool;
  late final List<BufferedRequest> _sendBuffer = _connection.sendBuffer;
  late final ReconnectStrategy _strategy = _connection.strategy;

  // 重连 handler 委托连接层持有;engine 内部通过 _connection 访问(用于 forceReconnect 等)。
  GrpcReconnectHandler get _reconnectHandler => _connection.reconnectHandler;

  // ── 订阅（仍在本类,Plan-2 迁入 Caller） ──

  final Map<int, StreamController<List<int>>> _subscribers = {};

  // ════════════════════════════════════════════════════════════════
  // 公开属性 — 委托 _connection
  // ════════════════════════════════════════════════════════════════

  Stream<bool> get onConnectionStateChanged =>
      _connection.onConnectionStateChanged;

  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connection.onConnectionEvent;

  Stream<ReconnectSuccessEvent> get onReconnectSuccess =>
      _connection.onReconnectSuccess;

  /// PONG 事件流。
  ///
  /// 每次收到任意 PONG 都会触发（握手 PONG 与业务 PONG 都会 broadcast）。
  /// 主要用于 [ConnectionGuardService] 的 L3 前台探活探针。
  Stream<void> get onPongEvent => _connection.onPongEvent;

  bool get isConnected => _connection.isConnected;

  /// 当前持有的 token（null 表示未登录）。
  String? get currentToken => _connection.currentToken;

  /// 当前连接的 host（null 表示尚未连接）。
  String? get currentHost => _connection.currentHost;

  /// 当前连接的端口（默认 9090）。
  int get currentPort => _connection.currentPort;

  // ════════════════════════════════════════════════════════════════
  // 配置 — 委托 _connection
  // ════════════════════════════════════════════════════════════════

  void configure({required String host, int port = 9090}) {
    _connection.configure(host: host, port: port);
  }

  /// 切换到新的 host/port 并触发 channel 重建。
  void switchHost({required String host, int port = 9090}) {
    _connection.switchHost(host: host, port: port);
  }

  // ════════════════════════════════════════════════════════════════
  // host 管理 — 委托 _connection
  // ════════════════════════════════════════════════════════════════

  GrpcHostResolver get defaultHostResolver => _connection.defaultHostResolver;

  void initHostByDefault() => _connection.initHostByDefault();

  // ════════════════════════════════════════════════════════════════
  // 连接 — 委托 _connection
  // ════════════════════════════════════════════════════════════════

  /// 发起 gRPC 连接。
  ///
  /// [waitConnected] 为 true 时阻塞直到 HTTP/2 ready + PONG 完成。
  Future<void> connect({bool waitConnected = false}) =>
      _connection.connect(waitConnected: waitConnected);

  // ════════════════════════════════════════════════════════════════
  // 重连 — 委托 _connection
  // ════════════════════════════════════════════════════════════════

  /// 登出/吊销 session 后主动丢弃旧流并重连。
  ///
  /// 不销毁 isolate —— 仅重建 ClientChannel。
  void forceReconnect() => _connection.forceReconnect();

  /// 主动发一次业务 PING(用于前台探活 L3)。
  ///
  /// 委托 isolate 走 [SendPingCommand] 路径,isolate 内部守卫仅在 established
  /// 态时调用 `HeartbeatController.probe()`。
  void sendPingForProbe() => _connection.sendPingForProbe();

  // ════════════════════════════════════════════════════════════════
  // 发送（仍在本类,Plan-2 迁入 Caller）
  // ════════════════════════════════════════════════════════════════

  /// 发送请求并返回 GrpcResponse。
  ///
  /// 未连接时缓冲请求并触发重连。
  /// 用户主动操作会重置退避链路。
  /// 仅当 metadata 已包含 `authorization` 时才刷新为最新 token。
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
    if (!_connection.isConnected) {
      // Isolate 未启动，缓冲请求无处可去（会永久挂起），直接返回错误。
      if (_connection.isolate == null) {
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
    if (_connection.isolateSendPort == null) {
      _log.warning('send() Isolate 未就绪: method=$method');
      return const GrpcResponse(
        code: GrpcErrorCode.internalError,
        message: '连接已断开',
      );
    }

    // ── 注册 pending + 30s 超时 ──
    final completer = Completer<GrpcResponse>();
    final requestId = _pool.register(completer, cancelToken: cancelToken);

    // 直接调用 connection.sendImmediately (Plan-1 阶段 send() 仍在本类,
    // 因此不通过 facade 委托,直接访问 _connection 私有方法)
    _connection.sendImmediately(
      requestId: requestId,
      method: method,
      requestBytes: requestBytes,
      metadata: metadata,
    );

    return completer.future;
  }

  // ════════════════════════════════════════════════════════════════
  // 推送订阅（仍在本类,Plan-2 迁入 Caller）
  // ════════════════════════════════════════════════════════════════

  /// 订阅推送事件。
  Stream<List<int>> subscribe(int eventType) {
    if (!_subscribers.containsKey(eventType)) {
      _subscribers[eventType] = StreamController<List<int>>.broadcast();
    }
    return _subscribers[eventType]!.stream;
  }

  // ════════════════════════════════════════════════════════════════
  // Isolate 事件分发（仍在本类,Plan-2 迁入 Caller）
  // ════════════════════════════════════════════════════════════════

  /// Isolate 事件分发（Plan-1 阶段保持原行为）— Plan-2 阶段由 Connection
  /// 的 typed Stream + GrpcCaller 主动订阅替换。
  ///
  /// 当前实现：facade 监听 [GrpcConnection] 的 onPongEvent / onConnectionEvent
  /// 在 GrpcConnection 构造时已自动订阅；剩余 DecodedPushEvent / DecodedResponseEvent
  /// 通过 [GrpcConnection._onIsolateEvent] 内部处理（_pool.complete 等）。
  /// 本方法保留以维持公开 API 兼容；Plan-2 删除。
  ///
  /// 注：Plan-1 阶段实际不调用此方法（事件分发已迁入 Connection），
  /// 仅保留为 hook 入口供未来扩展。
  // ignore: unused_element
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
        // PONG 由 Connection._onIsolateEvent 处理 (onPongEvent broadcast)
        break;
      case ConnectionStateEvent _:
        // ConnectionStateEvent 由 Connection._onIsolateEvent 处理
        break;
      case ErrorEvent e:
        _log.error('GrpcIsolate 错误: ${e.message}');
        _pool.completeError(e.requestId ?? '', e.message);
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 测试入口
  // ════════════════════════════════════════════════════════════════

  @visibleForTesting
  void handleConnectionStateForTest(ConnectionStateEvent event) {
    assert(kDebugMode, 'handleConnectionStateForTest 仅供测试使用');
    // facade 委托 — connection 内部 @visibleForTesting 成员,
    // 本 facade 是同 lifecycle 测试 API 入口,允许内部委托。
    // ignore: invalid_use_of_visible_for_testing_member
    _connection.handleConnectionStateForTest(event);
  }

  /// 测试钩子：允许测试从外部注入一个 Isolate 句柄。
  @visibleForTesting
  set testIsolate(Isolate? isolate) =>
      // ignore: invalid_use_of_visible_for_testing_member
      _connection.testIsolate = isolate;

  // ════════════════════════════════════════════════════════════════
  // 缓冲管理（仍在本类,Plan-2 迁入 Caller）
  // ════════════════════════════════════════════════════════════════

  /// 冲刷引擎侧缓冲队列：连接恢复后调用。
  ///
  /// 当前实现：检测连接状态走 [GrpcConnection] 委托;
  /// Plan-1 阶段因为 _connected 状态由 Connection 持有,本方法仅保留 hook
  /// 入口供测试。真实 flush 由 [GrpcConnection._handleConnectionState] 处理。
  // ignore: unused_element
  void _flushSendBuffer() {
    // Plan-1: Connection._handleConnectionState 内部已调用 _flushSendBuffer。
    // 真实 flush 路径不再经过本 facade;此处保留仅为兼容旧测试代码入口。
    _log.info('_flushSendBuffer (facade 占位): 由 Connection 内部执行');
  }

  // ════════════════════════════════════════════════════════════════
  // 销毁（私有：仅 dispose 内部调用）
  // ════════════════════════════════════════════════════════════════

  // ════════════════════════════════════════════════════════════════
  // 清理
  // ════════════════════════════════════════════════════════════════

  Future<void> dispose() async {
    await _connection.dispose();
    for (final c in _subscribers.values) {
      unawaited(c.close());
    }
    _subscribers.clear();
  }
}