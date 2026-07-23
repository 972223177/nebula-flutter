// ignore_for_file: prefer_final_fields

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../errors/heartbeat_failure.dart';
import '../../utils/nebula_logger.dart';
import 'connection_event.dart';
// BudgetExceeded is defined in connection_event.dart
import 'connection_health.dart';
import 'connection_health_calculator.dart';
import 'grpc_connection.dart';
import 'grpc_error_code.dart';
import 'grpc_isolate_event.dart';

/// ConnectionHealth 值对象生产器 — 聚合 12 细粒度 [ConnectionEvent] 流 + 维护 [ConnectionHealth] 快照。
///
/// ## 设计 (Phase 22 决策 D-01 / D-02 / D-07 / D-09 / D-11)
///
/// 独立于 GrpcConnection 的健康观测层：
/// - **输入**：订阅 [GrpcConnection.onConnectionEvent]（5 值粗粒度 `ConnectionStateType`），
///   在 [_handleEngineEvent] 映射成 12 类 [ConnectionEvent] 并 emit 到 [events] 流；
/// - **状态**：内部维护 [_currentHealth]（10 字段 [ConnectionHealth] 值对象），
///   所有字段变更通过 [ConnectionHealthCalculator] 公开 API（不直接 _copyWith）；
/// - **心跳调度**（Phase 22-03 决策 D-02）：业务心跳已从 isolate 迁入本类，
///   通过 [_startHeartbeat] / [_sendPing] / [_handlePong] 私有方法管理；
/// - **输出**：[events] 流（12 类事件）和 [currentHealth]（值快照）。
///
/// ## 与 ConnectionGuardService 的关系 (D-09 / D-10)
///
/// 双 Provider 保留：
/// - 本类是**底层**，提供原始 `Stream<ConnectionEvent>` + `ConnectionHealth`；
/// - [ConnectionGuardService] 是**高级门脸**，叠加 AppLifecycle / TopNotification。
///
/// UI 端按需订阅源：
/// - 调试 / DevTools：订阅 [connectionHealthMonitorProvider]，拿到原始事件流；
/// - 业务 banner：继续用 `connectionGuardProvider`，拿到封装后的 UI 友好事件。
class ConnectionHealthMonitor {
  static final _log = const NebulaLogger('HealthMonitor');

  /// 订阅的 Connection 实例（持有引用 = 订阅生命周期跟随 Connection Provider）。
  final GrpcConnection _connection;

  /// 业务心跳 jitter 范围下界（秒）。30~60s 与 HTTP/2 keepalive 互补。
  static const int _minPingSeconds = 30;

  /// 业务心跳 jitter 范围上界（秒）。
  static const int _maxPingSeconds = 60;

  /// 测试可注入 Random，默认生产用 Random()。@visibleForTesting 暴露。
  @visibleForTesting
  final Random random;

  /// 12 类 ConnectionEvent 对外广播流。
  ///
  /// 设计选择 `broadcast`：允许多个 UI 监听器独立订阅（DevTools / debug overlay / banner），
  /// 且事件丢失不致命（健康快照在 [currentHealth] 中可重读）。
  final StreamController<ConnectionEvent> _eventController =
      StreamController<ConnectionEvent>.broadcast();

  /// Engine 事件流的订阅句柄，在 [dispose] 中取消。
  StreamSubscription<ConnectionStateEvent>? _connectionEventSub;

  /// 当前健康值（10 字段 immutable 值对象）。
  ///
  /// 初始为 [ConnectionHealth.initial]（healthScore=100，无错误无重连）。
  ConnectionHealth _currentHealth = ConnectionHealth.initial;

  /// 当前会话 connected 时间戳（用于 `updateUptime`）。
  ///
  /// - `null` 表示未连接或已断开；
  /// - 在 `_handleEngineEvent` 收到 `ConnectionStateType.connected` 时设置锚点；
  /// - 收到 `disconnected` / `error` / `fatal` 时清空。
  DateTime? _connectedAt;

  /// 业务心跳周期定时器（30~60s jitter）。
  ///
  /// - `null` 表示未启动（初始 / 未连接）；
  /// - 在 `_handleEngineEvent` 收到 `connected` 时启动；
  /// - 在 `disconnected` / `error` / `fatal` 时停止；
  /// - 在 [dispose] 中强制取消。
  Timer? _heartbeatTimer;

  /// 最近一次 PING 发送时间戳（用于计算 RTT）。
  ///
  /// - `null` 表示当前未在等待 PONG（初始 / 收到 PONG 后 / 未连接）；
  /// - 在 [_sendPing] 私有方法中设置；
  /// - 在 [_handlePong] 中读取并清空。
  ///
  /// 注：`onPongEvent` 是 `Stream<void>`（不带时间戳），所以 RTT 只能通过
  /// 客户端记录 "PING 发送时刻" + "PONG 到达时刻" 的差值来计算。
  DateTime? _lastPingAt;

  /// PONG 事件流订阅句柄，在 [dispose] 中取消。
  StreamSubscription<void>? _pongSub;

  /// PONG 超时 Timer（D-16）：业务 PING 发出后 8s 内未收 PONG -> markHeartbeatFailure。
  static const Duration _pongTimeout = Duration(seconds: 8);
  Timer? _pongTimeoutTimer;

  /// 连续 PONG 超时次数（收到 PONG 时清零，超时时累加）。
  int _consecutiveMisses = 0;

  /// 注入 GrpcConnection，构造时立刻订阅 [GrpcConnection.onConnectionEvent] + [GrpcConnection.onPongEvent]。
  ///
  /// Provider 构造时（参考 [connectionHealthMonitorProvider]）注入 Engine，
  /// 本类不构造 Engine 实例也不持有 Engine 生命周期——Engine 由 Provider 容器管理。
  ///
  /// [random] 可选注入（测试场景），默认生产用 [Random]()。
  ConnectionHealthMonitor(this._connection, {Random? random})
      : random = random ?? Random() {
    _connectionEventSub = _connection.onConnectionEvent.listen(_handleEngineEvent);
    _setupPongListener();
    _log.info('ConnectionHealthMonitor 已创建并订阅 connection.onConnectionEvent + onPongEvent');
  }

  // ════════════════════════════════════════════════════════════════
  // 公开 API
  // ════════════════════════════════════════════════════════════════

  /// 12 类 ConnectionEvent 广播流。
  ///
  /// 包含 Engine 状态映射 + 内部状态机合成事件（reconnecting / in-grace-period / recovered）。
  /// UI / DevTools 按需 filter（决策 D-06）。
  Stream<ConnectionEvent> get events => _eventController.stream;

  /// 当前健康快照（[ConnectionHealth] 值对象）。
  ///
  /// UI 可直接监听此 getter（不可变，`state.copyWith`-style），
  /// 或订阅 [events] 流获取事件驱动更新通知。
  ConnectionHealth get currentHealth => _currentHealth;

  /// 记录一次 RTT 延迟（由 PONG 探针 / 外部探针调用，22-03 接入）。
  ///
  /// 内部调用 [ConnectionHealthCalculator.updateLatency]（公开 API），
  /// 确保 healthScore 重算 + immutable 重建，不直接 mutate [_currentHealth]。
  void recordLatency(Duration rtt) {
    _currentHealth = ConnectionHealthCalculator.updateLatency(
      _currentHealth,
      rtt,
    );
    _log.debug('recordLatency: rtt=$rtt, healthScore=${_currentHealth.healthScore}');
  }

  /// 当前会话的 connected 锚点时间戳（最近一次 connect 成功时设置）。
  ///
  /// - `null` 表示当前未连接 / 已断开；
  /// - 在 [ConnectionStateType.connected] 时设置，在 disconnect/error/fatal 时清空；
  /// - UI 端可基于此计算实时 uptime（`now - connectedAt`）。
  DateTime? get connectedAt => _connectedAt;

  /// 当前会话已持续时长（最近一次 connected → now）。
  ///
  /// - 未连接时返回 [Duration.zero]（UI 端无需 null 处理）；
  /// - 实时计算，不依赖 心跳控制器 tick——Phase 22-03 可改为基于
  ///   `Timer.periodic` 累积，与 [recordLatency] 同步刷新 [_currentHealth.uptime]。
  Duration get currentUptime {
    final anchor = _connectedAt;
    if (anchor == null) return Duration.zero;
    return DateTime.now().difference(anchor);
  }

  /// 释放资源：取消 Engine 订阅 + 关闭事件流 + 停止心跳。
  ///
  /// 由 Riverpod Provider 在 dispose 时触发（`ref.onDispose(monitor.dispose)`）。
  /// 多次调用幂等（null-check 保护）。
  Future<void> dispose() async {
    await _connectionEventSub?.cancel();
    _connectionEventSub = null;
    await _pongSub?.cancel();
    _pongSub = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = null;
    _lastPingAt = null;
    if (!_eventController.isClosed) {
      await _eventController.close();
    }
    _log.info('ConnectionHealthMonitor 已释放');
  }

  // ════════════════════════════════════════════════════════════════
  // 事件处理 — Engine → ConnectionEvent (5 → 12 映射)
  // ════════════════════════════════════════════════════════════════

  /// Engine 状态变更 → ConnectionEvent 转换入口。
  ///
  /// 决策 D-01 / D-02 / D-05：Engine 仅暴露 5 值粗粒度 [ConnectionStateType]，
  /// ConnectionHealthMonitor 内部状态机补充 7 类细粒度事件 + 启动/停止心跳调度。
  ///
  /// 5 → 12 映射 + 心跳联动：
  /// - `connecting` → [Connecting]
  /// - `connected` → [Connected] + 设置 [_connectedAt] 锚点 + 启动心跳 ([_startHeartbeat])
  /// - `disconnected` → [Disconnected]（reason: `networkLost`）+ 清空 [_connectedAt] + 停心跳
  /// - `error` → [FailedNetwork] + `recordFailure` 增量计数（DNS/TCP/TLS 类）+ 停心跳
  /// - `fatal` → [Failed]（code: `internalError`）+ `recordFailure` 终态失败 + 停心跳
  void _handleEngineEvent(ConnectionStateEvent event) {
    _log.debug('_handleEngineEvent: type=${event.type}, msg=${event.message}');
    switch (event.type) {
      case ConnectionStateType.connecting:
        _emit(const Connecting());
      case ConnectionStateType.connected:
        final at = DateTime.now();
        _connectedAt = at;
        _currentHealth = ConnectionHealthCalculator.resetUptime(
          _currentHealth,
          at,
        );
        _currentHealth = ConnectionHealthCalculator.resetFailures(
          _currentHealth,
        );
        // 连接就绪 → 启动心跳周期 (D-02)
        _startHeartbeat();
        _emit(Connected(at: at));
      case ConnectionStateType.disconnected:
        _connectedAt = null;
        _stopHeartbeat();
        _emit(const Disconnected(reason: DisconnectReason.networkLost));
      case ConnectionStateType.error:
        // 网络层错误（DNS/TCP/TLS），非 fatal → emit FailedNetwork + 增量计数
        final detail = event.message ?? 'unknown';
        _currentHealth = ConnectionHealthCalculator.recordFailure(
          _currentHealth,
          (code: GrpcErrorCode.internalError, message: detail),
        );
        _stopHeartbeat();
        // D-09: 退避预算耗尽时 emit BudgetExceeded
        if (_connection.isReconnectBlocked) {
          _emit(BudgetExceeded(
            retryCount: _connection.currentRetryCount,
            hourlyRetryCount: _connection.hourlyRetryCount,
            reason: detail,
          ));
        } else {
          _emit(FailedNetwork(detail: detail));
        }
      case ConnectionStateType.fatal:
        // 终态 fatal → emit Failed + 记录失败
        final message = event.message ?? 'fatal';
        _currentHealth = ConnectionHealthCalculator.recordFailure(
          _currentHealth,
          (code: GrpcErrorCode.internalError, message: message),
        );
        _stopHeartbeat();
        // D-09: 退避预算耗尽时 emit BudgetExceeded
        if (_connection.isReconnectBlocked) {
          _emit(BudgetExceeded(
            retryCount: _connection.currentRetryCount,
            hourlyRetryCount: _connection.hourlyRetryCount,
            reason: message,
          ));
        } else {
          _emit(Failed(code: GrpcErrorCode.internalError, message: message));
        }
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 事件处理 — 内部 ConnectionEvent 链 (12 子类穷举)
  // ════════════════════════════════════════════════════════════════

  /// 12 类 [ConnectionEvent] 处理器（公开给测试 / 内部状态机合成）。
  ///
  /// 每个 case 调用 [ConnectionHealthCalculator] 对应的字段更新函数，
  /// 严禁直接 `_currentHealth = _currentHealth.copyWith(...)`——
  /// 强制走 calculator 是 D-11 决策，避免遗漏 `computeHealthScore` 重算。
  ///
  /// sealed class 强制穷举：本 switch 出现未处理子类时编译期报错。
  void handleEvent(ConnectionEvent event) {
    switch (event) {
      case Connecting():
        // 状态过渡事件，不影响 health 字段；emit 到对外流
        _emit(event);
      case Connected(:final at):
        _currentHealth = ConnectionHealthCalculator.resetUptime(
          _currentHealth,
          at,
        );
        _currentHealth = ConnectionHealthCalculator.resetFailures(
          _currentHealth,
        );
        _emit(event);
      case Reconnecting():
        // attempt / nextBackoff 仅供 UI 展示,本类只关心"何时开始重连"。
        // 用 `DateTime.now()` 锚点驱动 `lastReconnectAt` + `reconnectCount` 增量。
        _currentHealth = ConnectionHealthCalculator.incrementReconnect(
          _currentHealth,
          DateTime.now(),
        );
        _emit(event);
      case Disconnected():
        // 非终态 — 调用方负责重置 _connectedAt（由 Engine 订阅路径处理），
        // 本处不重复清空，避免双源不一致。
        _emit(event);
      case Failed(:final int code, :final String message):
        _currentHealth = ConnectionHealthCalculator.recordFailure(
          _currentHealth,
          (code: code, message: message),
        );
        _emit(event);
      case AuthInProgress():
        _emit(event);
      case AuthDone():
        // 鉴权成功重置 isAuthExpired 标志
        _currentHealth = ConnectionHealthCalculator.markAuthValid(
          _currentHealth,
        );
        _emit(event);
      case FailedAuth():
        _currentHealth = ConnectionHealthCalculator.markAuthExpired(
          _currentHealth,
        );
        _emit(event);
      case FailedNetwork(:final String detail):
        _currentHealth = ConnectionHealthCalculator.recordFailure(
          _currentHealth,
          (code: GrpcErrorCode.internalError, message: detail),
        );
        _emit(event);
      case HandshakeProbing():
        // 过渡事件，不影响 health 字段
        _emit(event);
      case InGracePeriod():
        _currentHealth = ConnectionHealthCalculator.enterGrace(_currentHealth);
        _emit(event);
      case BudgetExceeded():
        // D-09: 退避预算耗尽 - 转发事件，不做额外 health 更新
        //（isReconnectBlocked 检查已在 _handleEngineEvent fatal case 完成）
        _emit(event);
      case Recovered(:final DateTime at):
        _currentHealth = ConnectionHealthCalculator.exitGrace(
          _currentHealth,
        );
        _currentHealth = ConnectionHealthCalculator.recordHeartbeat(
          _currentHealth,
          at,
        );
        _emit(event);
    }
  }

  /// 内部 helper：emit 事件到对外流（含 closed 状态守卫）。
  void _emit(ConnectionEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 心跳调度 (Phase 22-03 D-02 — 心跳控制器 已迁入本类)
  // ════════════════════════════════════════════════════════════════

  /// 启动业务心跳周期定时器（30~60s jitter）。
  ///
  /// 调用时机：[_handleEngineEvent] 收到 `ConnectionStateType.connected` 时。
  /// 内部使用 [Random] 生成 jitter 间隔，避免与对端 keepalive 节奏耦合。
  /// 已有 timer 会先取消（重入幂等）。
  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    final seconds =
        _minPingSeconds + random.nextInt(_maxPingSeconds - _minPingSeconds + 1);
    // Timer 构造器接受 void Function() 回调，_sendPing 无参符合。
    // 使用 Timer（不是 Timer.periodic）：_sendPing 内部会显式调用 _startHeartbeat()
    // 调度下一轮，避免 periodic 在取消/重启时与停止逻辑耦合。
    // ignore: prefer_function_declarations_over_variables
    final callback = () => _sendPing();
    _heartbeatTimer = Timer(Duration(seconds: seconds), callback);
    _log.debug('_startHeartbeat: 调度 ${seconds}s 后首次 PING');
  }

  /// 停止业务心跳（取消 timer + 清空 [_lastPingAt]）。
  ///
  /// 调用时机：[dispose] / 收到 `disconnected` / `error` / `fatal` 时。
  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _lastPingAt = null;
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = null;
  }

  /// 心跳 tick 回调（Timer 触发）：发 PING + 锚定 [_lastPingAt] + 启动 PONG 超时 Timer。
  ///
  /// 使用 [GrpcConnection.sendImmediately] 通用 API（D-15 方案 A）发送 PING，
  /// 不再依赖已删除的专用 PING 路径。
  ///
  /// 调度下一轮：再 schedule 一次 30~60s jitter（`_sendPing` 不自动 reschedule）。
  void _sendPing() {
    if (_eventController.isClosed) return; // disposed
    _lastPingAt = DateTime.now();
    _connection.sendImmediately(
      method: 'system/ping',
      requestId: 'ping-${_lastPingAt!.millisecondsSinceEpoch}',
      requestBytes: const <int>[],
      metadata: const {},
    );
    // 启动 PONG 超时 Timer（D-16）：8s 内未收 PONG -> markHeartbeatFailure
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = Timer(_pongTimeout, _onPongTimeout);
    _log.debug('_sendPing: at=$_lastPingAt, PONG 超时 Timer 已启动 (${_pongTimeout.inSeconds}s)');
    // 调度下一轮心跳（_sendPing 不自动 reschedule，必须显式排下一定时器）
    _startHeartbeat();
  }

  /// PONG 到达处理（订阅 [GrpcConnection.onPongEvent] 的回调）。
  ///
  /// ## 重要签名
  /// [GrpcConnection.onPongEvent] 是 `Stream<void>`（不带时间戳），所以本方法无参。
  ///
  /// 处理流程：
  /// 1. 防御：`_lastPingAt == null` → 直接 return（可能收到非探活 PONG，如握手 PONG）
  /// 2. 计算 RTT = `now - _lastPingAt`
  /// 3. `recordLatency(rtt)` 写延迟 + 重算 healthScore
  /// 4. `recordHeartbeat(now)` 更新 lastHeartbeat
  /// 5. 清空 `_lastPingAt`
  ///
  /// 注：不再 emit `AuthDone(token: '')` 作为心跳 ack 标记（WR-04 修复）--
  /// 心跳到达通过 `currentHealth.lastHeartbeat` + `latency` 变化体现，
  /// 避免污染 `AuthDone` 的鉴权完成语义。
  void _handlePong() {
    final sentAt = _lastPingAt;
    if (sentAt == null) {
      // 可能收到握手 PONG 或 dispose 后迟到事件 — 静默忽略
      _log.debug('_handlePong: _lastPingAt==null, 忽略非探活 PONG');
      return;
    }
    // 取消 PONG 超时 Timer + 重置连续超时计数（D-16）
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = null;
    _consecutiveMisses = 0;
    final rtt = DateTime.now().difference(sentAt);
    _lastPingAt = null;
    recordLatency(rtt);
    final now = DateTime.now();
    _currentHealth = ConnectionHealthCalculator.recordHeartbeat(
      _currentHealth,
      now,
    );
    // 心跳 ack 通过 currentHealth.lastHeartbeat + latency 变化体现（WR-04: 不再 emit AuthDone）
    _log.debug('_handlePong: rtt=$rtt, healthScore=${_currentHealth.healthScore}');
  }

  /// PONG 超时回调（D-16）：业务 PING 发出后 8s 内未收到 PONG。
  ///
  /// 检查 [_lastPingAt] 非空（即确实在等待 PONG），若非空调用
  /// [GrpcConnection.markHeartbeatFailure] 触发 fatal 重连路径，
  /// 由 [GrpcConnection._handleConnectionState] 内部 drain pool + 触发重连。
  void _onPongTimeout() {
    _pongTimeoutTimer = null;
    if (_lastPingAt == null) return; // 已被 _handlePong 清空（迟到 Timer）
    _consecutiveMisses++;
    final sentAt = _lastPingAt;
    _lastPingAt = null;
    _log.warning(
      '_onPongTimeout: PONG 超时 (sentAt=$sentAt, '
      'consecutiveMisses=$_consecutiveMisses) -> markHeartbeatFailure',
    );
    _connection.markHeartbeatFailure(const PongTimeoutHeartbeatFailure());
    // 停止心跳周期，等待重连后 _handleEngineEvent(connected) 重新 _startHeartbeat
    _stopHeartbeat();
  }

  /// 订阅 [GrpcConnection.onPongEvent]，将 PONG 转发到 [_handlePong]。
  ///
  /// 在构造函数中调用一次，订阅句柄存在 [_pongSub] 字段，[dispose] 中取消。
  void _setupPongListener() {
    _pongSub = _connection.onPongEvent.listen((_) => _handlePong());
    _log.debug('_setupPongListener: 已订阅 engine.onPongEvent');
  }
}
