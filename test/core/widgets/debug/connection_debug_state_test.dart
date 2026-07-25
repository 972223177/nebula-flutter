// test/core/widgets/debug/connection_debug_state_test.dart
//
// P0-X1 A3 修复：ConnectionDebugState 值对象单测。
//
// 范围：仅测值对象（ConnectionDebugState）。
// Notifier lifecycle（1s 轮询、事件订阅、release 短路）依赖真实底层 provider，
// 在 test 中初始化真实 gRPC 连接会失败；这部分覆盖通过真机 E2E 验证。
//
// 关联：code_review_phase22-27_connection.md §3.0.7 + §5 P0-X1

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';
import 'package:nebula_flutter/core/widgets/debug/connection_debug_state.dart';

void main() {
  group('ConnectionDebugState 值对象', () {
    test('initial 常量 所有字段为安全默认值', () {
      const s = ConnectionDebugState.initial;
      expect(s.health, ConnectionHealth.initial);
      expect(s.uptime, Duration.zero);
      expect(s.strategyDetail, '');
      expect(s.isReconnectBlocked, false);
      expect(s.metrics, ConnectionMetrics.initial);
      expect(s.pendingPoolSize, 0);
      expect(s.bufferSize, 0);
    });

    test('copyWith 仅改指定字段，未传字段保持原值', () {
      const base = ConnectionDebugState(
        health: ConnectionHealth.initial,
        uptime: Duration(seconds: 5),
        strategyDetail: 'online retry=0',
        isReconnectBlocked: true,
        metrics: ConnectionMetrics.initial,
        pendingPoolSize: 3,
        bufferSize: 2,
      );
      final updated = base.copyWith(
        pendingPoolSize: 99,
        bufferSize: 88,
      );

      // 改动字段
      expect(updated.pendingPoolSize, 99);
      expect(updated.bufferSize, 88);
      // 未传字段保持
      expect(updated.health, base.health);
      expect(updated.uptime, const Duration(seconds: 5));
      expect(updated.strategyDetail, 'online retry=0');
      expect(updated.isReconnectBlocked, true);
      expect(updated.metrics, base.metrics);
    });

    test('copyWith 单字段（metrics）正确', () {
      const base = ConnectionDebugState.initial;
      final updated = base.copyWith(
        metrics: const ConnectionMetrics(totalReconnects: 7),
      );
      expect(updated.metrics.totalReconnects, 7);
      // 其他字段保持
      expect(updated.health, base.health);
      expect(updated.pendingPoolSize, 0);
    });

    test('copyWith health 字段正确传递', () {
      const base = ConnectionDebugState.initial;
      final updated = base.copyWith(
        health: const ConnectionHealth(
          latency: Duration(milliseconds: 25),
          reconnectCount: 3,
          healthScore: 85,
        ),
      );
      expect(updated.health.latency, const Duration(milliseconds: 25));
      expect(updated.health.reconnectCount, 3);
      expect(updated.health.healthScore, 85);
    });

    test('copyWith uptime 字段正确传递', () {
      const base = ConnectionDebugState.initial;
      final updated = base.copyWith(uptime: const Duration(minutes: 2));
      expect(updated.uptime, const Duration(minutes: 2));
    });

    test('copyWith strategyDetail / isReconnectBlocked 字段正确传递', () {
      const base = ConnectionDebugState.initial;
      final updated = base.copyWith(
        strategyDetail: 'offline retry=5 consecutive=3',
        isReconnectBlocked: true,
      );
      expect(updated.strategyDetail, 'offline retry=5 consecutive=3');
      expect(updated.isReconnectBlocked, true);
    });
  });

  // A3 修复回归：ConnectionDebugPage 改用 connectionDebugStateProvider 后
  // 应能在 1s 内自动 rebuild（vs 修复前永远显示初始快照）。
  // 完整 E2E（真机观察 UI 自动刷新）由真机验证保证。
  // 单元测试聚焦：值对象 7 字段 + copyWith 行为正确。
  group('A3 修复回归', () {
    test('ConnectionDebugState 包含所有原 page 展示的 22 字段', () {
      // 原 page 展示项：
      // - health: 10 字段（latency/lastHeartbeat/reconnectCount/uptime/...
      //   /consecutiveFailures/isInGrace/lastReconnectAt/lastError/healthScore/isAuthExpired）
      // - uptime: 1 字段
      // - strategy: 2 字段（detail/isBlocked）
      // - metrics: 7 字段（totalReconnects/lastRtt/avgRtt/backoffHits/...
      //   /pendingPoolSize/bufferSize/uptime）
      // - pool: 2 字段（pendingPoolSize live / bufferSize live）
      // 合计 22 字段
      const s = ConnectionDebugState.initial;
      expect(s.health.latency, isA<Duration>());
      expect(s.health.lastHeartbeat, isA<DateTime?>());
      expect(s.health.reconnectCount, isA<int>());
      expect(s.health.uptime, isA<Duration>());
      expect(s.health.consecutiveFailures, isA<int>());
      expect(s.health.isInGrace, isA<bool>());
      expect(s.health.lastReconnectAt, isA<DateTime?>());
      expect(s.health.lastError, isA<({int code, String message})?>());
      expect(s.health.healthScore, isA<int>());
      expect(s.health.isAuthExpired, isA<bool>());
      expect(s.uptime, isA<Duration>());
      expect(s.strategyDetail, isA<String>());
      expect(s.isReconnectBlocked, isA<bool>());
      expect(s.metrics.totalReconnects, isA<int>());
      expect(s.metrics.lastRtt, isA<Duration>());
      expect(s.metrics.avgRtt, isA<Duration>());
      expect(s.metrics.backoffHits, isA<int>());
      expect(s.metrics.pendingPoolSize, isA<int>());
      expect(s.metrics.bufferSize, isA<int>());
      expect(s.metrics.uptime, isA<Duration>());
      expect(s.pendingPoolSize, isA<int>());
      expect(s.bufferSize, isA<int>());
    });
  });
}
