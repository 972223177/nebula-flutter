import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/buffer_overflow_bus.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller_provider.dart';

/// Debug-only 连接指标 Notifier（Phase 27 D-04 + §3 W2 修复）。
///
/// **kReleaseMode 下不初始化**：直接返回 [ConnectionMetrics.initial]，
/// 不订阅任何流、不启动 Timer，生产环境无开销。
///
/// Debug 模式下：
/// - 订阅 [connectionHealthMonitorProvider.events] 流
///   - Reconnecting 事件 -> totalReconnects +1
///   - BudgetExceeded 事件 -> backoffHits +1
/// - 订阅 [BufferOverflowBus]（§3 W2 修复）：
///   - dropOldest 事件 -> bufferOverflowDropCount +1
///   - rejectNew 事件 -> bufferOverflowRejectCount +1
/// - Timer.periodic(5s) 轮询：
///   - lastRtt / avgRtt 从 monitor.currentHealth.latency
///   - pendingPoolSize / bufferSize 从 caller getter
///   - uptime 从 monitor.currentUptime
class ConnectionMetricsNotifier extends Notifier<ConnectionMetrics> {
  StreamSubscription<ConnectionEvent>? _eventSub;
  StreamSubscription<BufferOverflowKind>? _overflowSub;
  Timer? _pollTimer;
  final List<Duration> _rttHistory = [];

  @override
  ConnectionMetrics build() {
    if (kReleaseMode) return ConnectionMetrics.initial;

    final monitor = ref.watch(connectionHealthMonitorProvider);
    final caller = ref.watch(grpcCallerProvider);

    _eventSub = monitor.events.listen((event) {
      switch (event) {
        case Reconnecting():
          state = state.copyWith(
            totalReconnects: state.totalReconnects + 1,
          );
        case BudgetExceeded():
          state = state.copyWith(
            backoffHits: state.backoffHits + 1,
          );
        default:
          break;
      }
    });

    // §3 W2 修复：订阅 SendBuffer 溢出事件总线。
    // 单例 broadcast Stream 避免循环依赖（GrpcCaller 不注入 callback）。
    _overflowSub = BufferOverflowBus.instance.stream.listen((kind) {
      switch (kind) {
        case BufferOverflowKind.dropOldest:
          state = state.copyWith(
            bufferOverflowDropCount: state.bufferOverflowDropCount + 1,
          );
        case BufferOverflowKind.rejectNew:
          state = state.copyWith(
            bufferOverflowRejectCount: state.bufferOverflowRejectCount + 1,
          );
      }
    });

    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final health = monitor.currentHealth;
      final rtt = health.latency;
      _rttHistory.add(rtt);
      if (_rttHistory.length > 10) _rttHistory.removeAt(0);

      final avgMs = _rttHistory.isEmpty
          ? 0
          : _rttHistory.fold<int>(0, (sum, r) => sum + r.inMilliseconds) ~/
              _rttHistory.length;

      state = state.copyWith(
        lastRtt: rtt,
        avgRtt: Duration(milliseconds: avgMs),
        pendingPoolSize: caller.pendingPoolSize,
        bufferSize: caller.bufferSize,
        uptime: monitor.currentUptime,
      );
    });

    ref.onDispose(() {
      _eventSub?.cancel();
      _overflowSub?.cancel();
      _pollTimer?.cancel();
      _rttHistory.clear();
    });

    return ConnectionMetrics.initial;
  }
}

/// Debug-only 连接指标 Provider。
///
/// 生产环境（kReleaseMode）下返回 [ConnectionMetrics.initial]，无副作用。
final connectionMetricsProvider =
    NotifierProvider<ConnectionMetricsNotifier, ConnectionMetrics>(
  ConnectionMetricsNotifier.new,
);
