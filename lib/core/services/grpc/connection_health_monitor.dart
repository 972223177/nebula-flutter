import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../utils/nebula_logger.dart';
import 'connection_event.dart';
// BudgetExceeded is defined in connection_event.dart
import '../../errors/heartbeat_failure.dart';
import 'connection_health.dart';
import 'connection_health_calculator.dart';
import 'grpc_connection.dart';
import 'grpc_error_code.dart';
import 'grpc_isolate_event.dart';
import 'heartbeat_service.dart';

/// ConnectionHealth 值对象生产器 — 聚合 12 细粒度 [ConnectionEvent] 流 + 维护 [ConnectionHealth] 快照。
///
/// ## 设计 (Phase 22 决策 D-01 / D-02 / D-07 / D-09 / D-11)
///
/// 独立于 GrpcConnection 的健康观测层：
/// - **输入**：订阅 [GrpcConnection.onConnectionEvent]（5 值粗粒度 `ConnectionStateType`），
///   在 [_handleEngineEvent] 映射成 12 类 [ConnectionEvent] 并 emit 到 [events] 流；
/// - **状态**：内部维护 [_currentHealth]（10 字段 [ConnectionHealth] 值对象），
///   所有字段变更通过 [ConnectionHealthCalculator] 公开 API（不直接 _copyWith）；
/// - **心跳委托**（Phase 26 D-03）：业务心跳已从本类迁出到独立 [HeartbeatService]，
///   本类只设置回调，不直接管理 Timer/PONG 订阅/超时检测；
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

  /// 心跳服务（Phase 26 D-03 委托）：本类不再直接管理 Timer/PONG 订阅/超时检测。
  late final HeartbeatService _heartbeatService;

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

  /// 注入 GrpcConnection，构造时立刻订阅 [GrpcConnection.onConnectionEvent] +
  /// 创建 [HeartbeatService] 委托心跳。
  ///
  /// Provider 构造时（参考 [connectionHealthMonitorProvider]）注入 Engine，
  /// 本类不构造 Engine 实例也不持有 Engine 生命周期——Engine 由 Provider 容器管理。
  ///
  /// [heartbeatServiceFactory] 是 Phase 26 D-XX 新增的注入点：测试场景可注入
  /// 自定义 HeartbeatService（短 interval / 自定义 Random / 自定义回调），
  /// 验证 Monitor ↔ HeartbeatService 协作（默认 null 时按生产参数创建）。
  ConnectionHealthMonitor(
    this._connection, {
    HeartbeatService Function(GrpcConnection)? heartbeatServiceFactory,
  }) {
    _connectionEventSub = _connection.onConnectionEvent.listen(_handleEngineEvent);
    if (heartbeatServiceFactory != null) {
      // Phase 26 D-XX：测试场景可注入自定义 HeartbeatService（短 interval / Random），
      // 回调由 Monitor 通过 [bindHeartbeatCallbacks] 后置绑定，避免 factory 构造时
      // 引用 Monitor 的循环依赖。
      _heartbeatService = heartbeatServiceFactory(_connection);
    } else {
      _heartbeatService = HeartbeatService(
        _connection,
        onPongReceived: (rtt) {
          recordLatency(rtt);
          _currentHealth = ConnectionHealthCalculator.recordHeartbeat(
            _currentHealth,
            DateTime.now(),
          );
        },
        onPongTimeout: (failure) {
          _connection.markHeartbeatFailure(failure);
        },
      );
    }
    _log.info('ConnectionHealthMonitor 已创建（心跳委托给 HeartbeatService）');
  }

  /// Phase 26 D-XX：测试场景在 [heartbeatServiceFactory] 注入自定义 HeartbeatService
  /// 后，可通过本方法后置绑定回调（生产代码不应调用）。
  ///
  /// 示例用法：
  /// ```dart
  /// monitor = ConnectionHealthMonitor(engine, heartbeatServiceFactory: ...);
  /// monitor.bindHeartbeatCallbacks(
  ///   onPongReceived: (rtt) => monitor.recordLatency(rtt),
  ///   onPongTimeout: (failure) => monitor.markHeartbeatFailure(failure),
  /// );
  /// ```
  @visibleForTesting
  void bindHeartbeatCallbacks({
    void Function(Duration rtt)? onPongReceived,
    void Function(HeartbeatFailure failure)? onPongTimeout,
  }) {
    _heartbeatService.bindCallbacks(
      onPongReceived: onPongReceived ??
          (rtt) {
            recordLatency(rtt);
            _currentHealth = ConnectionHealthCalculator.recordHeartbeat(
              _currentHealth,
              DateTime.now(),
            );
          },
      onPongTimeout: onPongTimeout ??
          (failure) {
            _connection.markHeartbeatFailure(failure);
          },
    );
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

  /// 记录一次 RTT 延迟（由 [HeartbeatService] 的 `onPongReceived` 回调调用）。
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

  /// 释放资源：取消 Engine 订阅 + 关闭事件流 + 释放心跳服务。
  ///
  /// 由 Riverpod Provider 在 dispose 时触发（`ref.onDispose(monitor.dispose)`）。
  /// 多次调用幂等（null-check 保护）。
  Future<void> dispose() async {
    await _heartbeatService.dispose();
    await _connectionEventSub?.cancel();
    _connectionEventSub = null;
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
  /// ConnectionHealthMonitor 内部状态机补充 7 类细粒度事件。
  ///
  /// 5 → 12 映射 + 心跳委托：
  /// - `connecting` → [Connecting]
  /// - `connected` → [Connected] + 设置 [_connectedAt] 锚点 + 启动心跳（`_heartbeatService.start()`）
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
        // 连接就绪 → 委托心跳给 HeartbeatService 启动周期 (D-03)
        _heartbeatService.start();
        _emit(Connected(at: at));
      case ConnectionStateType.disconnected:
        _connectedAt = null;
        _heartbeatService.stop();
        _emit(const Disconnected(reason: DisconnectReason.networkLost));
      case ConnectionStateType.error:
        // 网络层错误（DNS/TCP/TLS），非 fatal → emit FailedNetwork + 增量计数
        final detail = event.message ?? 'unknown';
        _currentHealth = ConnectionHealthCalculator.recordFailure(
          _currentHealth,
          (code: GrpcErrorCode.internalError, message: detail),
        );
        _heartbeatService.stop();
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
        _heartbeatService.stop();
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
}
