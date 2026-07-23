import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../errors/heartbeat_failure.dart';
import '../../utils/nebula_logger.dart';
import 'cancel_token.dart';
import 'grpc_caller.dart';
import 'grpc_connection.dart';
import 'grpc_error_code.dart';
import 'grpc_host_resolver.dart';
import 'grpc_isolate_event.dart';
import 'grpc_response.dart';

/// gRPC 引擎 facade（Phase 23 ENGINE-SPLIT — Plan-2 完整 facade）。
///
/// ## Plan-2 阶段
/// 本类已缩为**完整 facade**，内部职责全部下沉到双层：
/// - 连接层职责（gRPC channel + Isolate 生命周期 + 重连编排 + 4 state controller +
///   3 inbound typed controller + host 配置 + token 回调）— 委托 [GrpcConnection]。
/// - 分发层职责（PendingPool + sendBuffer + _subscribers + method 路由 +
///   3 inbound controller 类型分流 + 守门 + buffer 行为零变更）— 委托 [GrpcCaller]。
///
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

  /// 连接层 facade — 持有 gRPC channel + Isolate 生命周期 + 重连 + 7 controller + token。
  /// Plan-1 阶段新增；Plan-6 与本类同步删除。
  late final GrpcConnection _connection = GrpcConnection(getToken: _getToken);

  /// 分发层 facade — 持有 PendingPool + sendBuffer + _subscribers + 3 inbound controller
  /// + method 路由 + 守门逻辑。Plan-2 阶段新增；Plan-6 与本类同步删除。
  ///
  /// ## D-17 单向依赖
  /// Caller 持 Connection 引用但不反向持;Connection 不知道 Caller 存在。
  ///
  /// ## D-08 两层各持 getToken
  /// Engine 与 Connection / Caller 三层独立持有 token 回调;Caller 内部刷新 token 时
  /// 不依赖 Engine。
  late final GrpcCaller _caller = GrpcCaller(
    connection: _connection,
    getToken: _getToken,
  );

  /// 构造 [GrpcEngine]，注入 token 读取回调。
  ///
  /// [_getToken] 必须是**回调**（`() => TokenManager.getToken()`），而非具体 token 字符串，
  /// 以保证后续刷新 token 后被实时读取到。
  GrpcEngine({required this._getToken});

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
  ///
  /// Plan-2 阶段需要先 drain Caller 的 _sendBuffer (Plan-1 阶段 Connection 的
  /// _reconnectHandler.drainBuffer 仍排空 Connection._sendBuffer, 但 send 路径
  /// 已迁入 Caller, Connection._sendBuffer 为空); 再委托 _connection.forceReconnect()。
  void forceReconnect() {
    _caller.drainSendBufferForForceReconnect();
    _connection.forceReconnect();
  }

  /// 通用发送 API（D-15 方案 A）- Plan-4 临时 facade 委托，
  /// 供 [ConnectionHealthMonitor] / [ConnectionGuardService] 发送 PING 探活。
  /// Plan-3a 迁移消费者到 `grpcConnectionProvider` 后此委托删除。
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) =>
      _connection.sendImmediately(
        method: method,
        requestId: requestId,
        requestBytes: requestBytes,
        metadata: metadata,
      );

  /// 心跳失败标记 API（D-16）- Plan-4 临时 facade 委托，
  /// 供 [ConnectionHealthMonitor] 在 PONG 超时后触发 fatal 重连路径。
  /// Plan-3a 迁移消费者到 `grpcConnectionProvider` 后此委托删除。
  void markHeartbeatFailure(HeartbeatFailure failure) =>
      _connection.markHeartbeatFailure(failure);

  // ════════════════════════════════════════════════════════════════
  // 发送 — 委托 _caller (Plan-2 阶段完整迁入)
  // ════════════════════════════════════════════════════════════════

  /// 发送请求并返回 GrpcResponse。
  ///
  /// 未连接时缓冲请求并触发重连。
  /// 用户主动操作会重置退避链路。
  /// 仅当 metadata 已包含 `authorization` 时才刷新为最新 token。
  ///
  /// Plan-2 阶段委托给 [_caller]；本方法保留仅为兼容 9 个生产 site（Plan-3a 切换）。
  Future<GrpcResponse> send(
    String method,
    List<int> requestBytes, {
    Map<String, String> metadata = const {},
    CancelToken? cancelToken,
  }) {
    // ── 边界校验 — Plan-2 阶段保留 facade 入口校验（与 Plan-1 等价） ──
    if (!_methodPattern.hasMatch(method)) {
      _log.warning('send() 拒绝非法 method: "$method"');
      return Future.value(
        const GrpcResponse(
          code: GrpcErrorCode.invalidRequest,
          message: '非法请求',
        ),
      );
    }
    if (requestBytes.length > _maxRequestBytes) {
      _log.warning(
        'send() 拒绝超大请求: method=$method, bytes=${requestBytes.length}',
      );
      return Future.value(
        GrpcResponse(
          code: GrpcErrorCode.requestTooLarge,
          message: '请求过大: ${requestBytes.length} bytes（上限 $_maxRequestBytes）',
        ),
      );
    }
    // ── 委托给 Caller (Plan-2 后 send 路径完整在 Caller 内) ──
    return _caller.send(
      method,
      requestBytes,
      metadata: metadata,
      cancelToken: cancelToken,
    );
  }

  // ════════════════════════════════════════════════════════════════
  // 推送订阅 — 委托 _caller (Plan-2 阶段完整迁入)
  // ════════════════════════════════════════════════════════════════

  /// 订阅推送事件。
  ///
  /// Plan-2 阶段委托给 [_caller];Caller 内部持有 _subscribers 与 method demux 逻辑。
  Stream<List<int>> subscribe(int eventType) => _caller.subscribe(eventType);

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
  // 销毁（私有：先 _caller 后 _connection — D-18 反向构造顺序）
  // ════════════════════════════════════════════════════════════════

  Future<void> dispose() async {
    // D-18: Riverpod 反向构造顺序 dispose —— Caller（后构）先 dispose，
    // Connection（先构）后 dispose。Caller.dispose 内部 cancel inbound
    // subscriptions + drain pool/buffer;Connection.dispose 内部 close
    // 所有 controller + kill isolate。
    await _caller.dispose();
    await _connection.dispose();
  }
}