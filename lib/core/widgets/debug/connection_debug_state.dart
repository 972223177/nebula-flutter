// lib/core/widgets/debug/connection_debug_state.dart
//
// P0-X1 修复：ConnectionDebugPage 状态不更新。
//
// 根因：原 page 用 `ref.watch(connectionHealthMonitorProvider)` 等 4 个普通
// `Provider<T>`，Riverpod 不会因 T 内部字段变化而 rebuild（对象引用不变）。
// 修复：新增一个 `NotifierProvider<Notifier<ConnectionDebugState>, State>`，
// 该 Notifier 内部 1s 轮询 + 订阅事件流，state 变化触发 UI rebuild。
//
// 设计选择（不替换原 Provider 的原因）：
// - 原 4 个 provider 已在 50+ 处使用，替换成本高
// - NotifierProvider 模式与 connectionMetricsProvider 完全一致
// - debug-only 守卫保留（kReleaseMode 短路返回 initial）
//
// 关联：code_review_phase22-27_connection.md §3.0.7 + §5 P0-X1
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';

/// ConnectionDebugPage 一次性拿到的所有状态快照（不可变值对象）。
///
/// 22 字段覆盖原 page 全部展示项：
/// - 10 health 字段（latency/lastHeartbeat/reconnectCount/uptime/
///   consecutiveFailures/isInGrace/lastReconnectAt/lastError/
///   healthScore/isAuthExpired）
/// - 1 uptime
/// - 2 strategy 字段（detail/isBlocked）
/// - 7 metrics 字段（与 [ConnectionMetrics] 完全一致）
/// - 2 pool 字段（pendingPoolSize/bufferSize）—— 比 metrics 中略实时（轮询间隔 1s）
@immutable
class ConnectionDebugState {
  final ConnectionHealth health;
  final Duration uptime;
  final String strategyDetail;
  final bool isReconnectBlocked;
  final ConnectionMetrics metrics;
  final int pendingPoolSize;
  final int bufferSize;

  const ConnectionDebugState({
    required this.health,
    required this.uptime,
    required this.strategyDetail,
    required this.isReconnectBlocked,
    required this.metrics,
    required this.pendingPoolSize,
    required this.bufferSize,
  });

  /// 初始 state：所有字段取安全默认值。
  ///
  /// 注：health 不能为 null，所以用 `ConnectionHealth.initial` 兜底。
  static const ConnectionDebugState initial = ConnectionDebugState(
    health: ConnectionHealth.initial,
    uptime: Duration.zero,
    strategyDetail: '',
    isReconnectBlocked: false,
    metrics: ConnectionMetrics.initial,
    pendingPoolSize: 0,
    bufferSize: 0,
  );

  ConnectionDebugState copyWith({
    ConnectionHealth? health,
    Duration? uptime,
    String? strategyDetail,
    bool? isReconnectBlocked,
    ConnectionMetrics? metrics,
    int? pendingPoolSize,
    int? bufferSize,
  }) {
    return ConnectionDebugState(
      health: health ?? this.health,
      uptime: uptime ?? this.uptime,
      strategyDetail: strategyDetail ?? this.strategyDetail,
      isReconnectBlocked: isReconnectBlocked ?? this.isReconnectBlocked,
      metrics: metrics ?? this.metrics,
      pendingPoolSize: pendingPoolSize ?? this.pendingPoolSize,
      bufferSize: bufferSize ?? this.bufferSize,
    );
  }
}

/// Debug-only Notifier：1s 轮询 + 事件流订阅。
///
/// 行为：
/// - 1s Timer 轮询 4 个数据源（health/uptime/strategy/pool size）
/// - 订阅 `monitor.events`（立即响应 state 变化，如 Reconnecting/BudgetExceeded）
/// - 订阅 `connection.onConnectionStateChanged`（立即响应 connected/disconnected）
///
/// kReleaseMode 下 build() 直接返回 [ConnectionDebugState.initial]，无副作用。
class ConnectionDebugNotifier extends Notifier<ConnectionDebugState> {
  Timer? _pollTimer;
  StreamSubscription<ConnectionEvent>? _eventSub;
  StreamSubscription<bool>? _stateSub;

  @override
  ConnectionDebugState build() {
    if (kReleaseMode) return ConnectionDebugState.initial;

    final monitor = ref.watch(connectionHealthMonitorProvider);
    final connection = ref.watch(grpcConnectionProvider);
    final caller = ref.watch(grpcCallerProvider);
    // metrics 仍由独立 NotifierProvider 管理（5s 轮询 + RTT history），这里 ref.watch
    // 让 metrics 变化时同时触发 ConnectionDebugState rebuild。Debug-only 双订阅可接受。
    final metrics = ref.watch(connectionMetricsProvider);

    // 1) 订阅 monitor.events：state 变化（Reconnecting/BudgetExceeded/...）时立即刷新
    _eventSub = monitor.events.listen((_) {
      _refresh(monitor, connection, caller, metrics);
    });

    // 2) 订阅 connection.onConnectionStateChanged：连接/断开时立即刷新
    _stateSub = connection.onConnectionStateChanged.listen((_) {
      _refresh(monitor, connection, caller, metrics);
    });

    // 3) 1s 轮询：health 内部定时重算 + pool size 实时变化
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _refresh(monitor, connection, caller, metrics);
    });

    ref.onDispose(() {
      _pollTimer?.cancel();
      _eventSub?.cancel();
      _stateSub?.cancel();
    });

    // 首次刷新推迟到 microtask（build 完成后才能调 `state = ...`，
    // 否则会触发 "Tried to read the state of an uninitialized provider"）。
    Future.microtask(() {
      if (!ref.mounted) return;
      _refresh(monitor, connection, caller, metrics);
    });
    return ConnectionDebugState.initial;
  }

  void _refresh(
    ConnectionHealthMonitor monitor,
    GrpcConnection connection,
    GrpcCaller caller,
    ConnectionMetrics metrics,
  ) {
    state = state.copyWith(
      health: monitor.currentHealth,
      uptime: monitor.currentUptime,
      strategyDetail: connection.strategy.detail,
      isReconnectBlocked: connection.isReconnectBlocked,
      metrics: metrics,
      pendingPoolSize: caller.pendingPoolSize,
      bufferSize: caller.bufferSize,
    );
  }
}

/// Debug-only NotifierProvider。
///
/// 生产环境（kReleaseMode）下返回 [ConnectionDebugState.initial]，无副作用。
final connectionDebugStateProvider =
    NotifierProvider<ConnectionDebugNotifier, ConnectionDebugState>(
  ConnectionDebugNotifier.new,
);
