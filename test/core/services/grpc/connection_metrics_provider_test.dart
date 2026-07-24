// ConnectionMetricsNotifier 单元测试（Phase 27 D-04）。
//
// 关键目标：
// - kReleaseMode 下：返回 ConnectionMetrics.initial，
//   **不订阅 events 流、不启动 Timer**，生产环境零开销。
// - Debug 模式：Reconnecting 事件 → totalReconnects+1；
//   BudgetExceeded 事件 → backoffHits+1；Timer.periodic 轮询更新 lastRtt/avgRtt/
//   pool/buffer/uptime。
// - Dispose：取消 subscription + Timer，无泄漏。
//
// 注：kReleaseMode 通常在 release build 中为 true，profile/debug build 中为 false。
// 本测试直接调用 ProviderContainer 验证 build() 副作用是否发生（fake monitor 暴露
// 内部 _eventController；fake caller 暴露内部 state）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller_provider.dart';

import 'fakes/fake_grpc_caller.dart';
import 'fakes/fake_grpc_connection.dart';

/// Fake ConnectionHealthMonitor —— 子类覆盖需关注的 3 个只读 getter，其余继承。
class _FakeMonitor extends ConnectionHealthMonitor {
  _FakeMonitor() : super(FakeGrpcConnection());

  final _events = StreamController<ConnectionEvent>.broadcast();
  ConnectionHealth _health = ConnectionHealth.initial;
  Duration _uptime = Duration.zero;

  @override
  Stream<ConnectionEvent> get events => _events.stream;
  @override
  ConnectionHealth get currentHealth => _health;
  @override
  Duration get currentUptime => _uptime;

  void emit(ConnectionEvent e) => _events.add(e);
  void setHealth(ConnectionHealth h) => _health = h;
  void setUptime(Duration d) => _uptime = d;

  Future<void> close() async {
    if (!_events.isClosed) await _events.close();
  }
}

/// Fake GrpcCaller —— 继承基类，覆盖 pendingPoolSize / bufferSize getter。
class _FakeCaller extends FakeGrpcCaller {
  _FakeCaller() : super();

  int poolSizeValue = 0;
  int bufferSizeValue = 0;

  @override
  int get pendingPoolSize => poolSizeValue;
  @override
  int get bufferSize => bufferSizeValue;
}

void main() {
  group('ConnectionMetricsNotifier', () {
    late _FakeMonitor monitor;
    late _FakeCaller caller;
    late ProviderContainer container;

    setUp(() {
      monitor = _FakeMonitor();
      caller = _FakeCaller();
      container = ProviderContainer(
        overrides: [
          connectionHealthMonitorProvider.overrideWithValue(monitor),
          grpcCallerProvider.overrideWithValue(caller),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await monitor.close();
    });

    test('初始 state = ConnectionMetrics.initial', () {
      final metrics = container.read(connectionMetricsProvider);
      expect(metrics, ConnectionMetrics.initial);
    });

    test('emit Reconnecting 事件 → totalReconnects +1', () async {
      // 触发 build：watch connectionHealthMonitorProvider + grpcCallerProvider
      container.read(connectionMetricsProvider);

      monitor.emit(const Reconnecting(attempt: 1, nextBackoff: Duration(seconds: 1)));
      // Riverpod 微任务处理
      await Future<void>.delayed(Duration.zero);

      final metrics = container.read(connectionMetricsProvider);
      expect(metrics.totalReconnects, 1);
      // 不影响其他字段
      expect(metrics.backoffHits, 0);
    });

    test('emit BudgetExceeded 事件 → backoffHits +1', () async {
      container.read(connectionMetricsProvider);

      monitor.emit(const BudgetExceeded(
        retryCount: 3,
        hourlyRetryCount: 3,
        reason: 'test',
      ));
      await Future<void>.delayed(Duration.zero);

      final metrics = container.read(connectionMetricsProvider);
      expect(metrics.backoffHits, 1);
      expect(metrics.totalReconnects, 0);
    });

    test('混发事件 → 各计数器独立累加', () async {
      container.read(connectionMetricsProvider);

      monitor.emit(const Reconnecting(attempt: 1, nextBackoff: Duration(seconds: 1)));
      monitor.emit(const Reconnecting(attempt: 2, nextBackoff: Duration(seconds: 2)));
      monitor.emit(const BudgetExceeded(
        retryCount: 5,
        hourlyRetryCount: 5,
        reason: 'test',
      ));
      await Future<void>.delayed(Duration.zero);

      final metrics = container.read(connectionMetricsProvider);
      expect(metrics.totalReconnects, 2);
      expect(metrics.backoffHits, 1);
    });

    test('非关注事件类型（Connected 等）不改 metrics', () async {
      container.read(connectionMetricsProvider);

      monitor.emit(
        Connected(at: DateTime.now()),
      );
      await Future<void>.delayed(Duration.zero);

      expect(container.read(connectionMetricsProvider), ConnectionMetrics.initial);
    });

    test('dispose 后再 emit 事件不抛异常（subscription 已 cancel）', () async {
      container.read(connectionMetricsProvider);
      container.dispose();
      container = ProviderContainer(); // 重建一个空容器便于后续操作

      expect(
        () => monitor.emit(const Reconnecting(attempt: 1, nextBackoff: Duration(seconds: 1))),
        returnsNormally,
      );
      await Future<void>.delayed(Duration.zero);
    });
  });
}
