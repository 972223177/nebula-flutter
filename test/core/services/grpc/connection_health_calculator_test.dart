import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_calculator.dart';

void main() {
  group('ConnectionHealthCalculator 字段更新', () {
    test('updateLatency 写入 latency 并重算 healthScore', () {
      const base = ConnectionHealth();
      final next = ConnectionHealthCalculator.updateLatency(
        base,
        const Duration(milliseconds: 500),
      );
      expect(next.latency, const Duration(milliseconds: 500));
      // 500ms → latencyPenalty = 5, healthScore = 100 - 5 = 95
      expect(next.healthScore, 95);
    });

    test('recordHeartbeat 写入 lastHeartbeat 不重算 score', () {
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      const base = ConnectionHealth(healthScore: 50);
      final next = ConnectionHealthCalculator.recordHeartbeat(base, ts);
      expect(next.lastHeartbeat, ts);
      expect(next.healthScore, 50); // score 未变
    });

    test('incrementReconnect +1 count + 设 lastReconnectAt + 清零 failures + 清 lastError', () {
      const base = ConnectionHealth(
        reconnectCount: 2,
        consecutiveFailures: 3,
        lastError: (code: 1005, message: 'old'),
      );
      final ts = DateTime.fromMillisecondsSinceEpoch(1750000000000);
      final next = ConnectionHealthCalculator.incrementReconnect(base, ts);
      expect(next.reconnectCount, 3);
      expect(next.lastReconnectAt, ts);
      expect(next.consecutiveFailures, 0);
      expect(next.lastError, isNull);
    });

    test('recordFailure +1 consecutiveFailures + 写入 lastError + 重算 score', () {
      const base = ConnectionHealth(consecutiveFailures: 1, healthScore: 90);
      final next = ConnectionHealthCalculator.recordFailure(
        base,
        (code: 1008, message: 'timeout'),
      );
      expect(next.consecutiveFailures, 2);
      expect(next.lastError?.code, 1008);
      expect(next.lastError?.message, 'timeout');
      // consecutiveFailures=2 → 扣 20 分, score 100-0-20=80
      expect(next.healthScore, 80);
    });

    test('enterGrace 设置 isInGrace=true + 扣 30 分', () {
      const base = ConnectionHealth();
      final until = DateTime.fromMillisecondsSinceEpoch(1800000000000);
      final next = ConnectionHealthCalculator.enterGrace(base, until);
      expect(next.isInGrace, isTrue);
      expect(next.healthScore, 70); // 100 - 30
      // 参数显式使用避免 unused_local_variable
      expect(until.millisecondsSinceEpoch, 1800000000000);
    });

    test('exitGrace 设置 isInGrace=false', () {
      const base = ConnectionHealth(isInGrace: true, healthScore: 70);
      final next = ConnectionHealthCalculator.exitGrace(base);
      expect(next.isInGrace, isFalse);
      // 退出 grace → score 回升到 100
      expect(next.healthScore, 100);
    });

    test('markAuthExpired 设置 isAuthExpired=true', () {
      const base = ConnectionHealth();
      final next = ConnectionHealthCalculator.markAuthExpired(base);
      expect(next.isAuthExpired, isTrue);
    });

    test('markAuthValid 设置 isAuthExpired=false', () {
      const base = ConnectionHealth(isAuthExpired: true);
      final next = ConnectionHealthCalculator.markAuthValid(base);
      expect(next.isAuthExpired, isFalse);
    });

    test('resetUptime 重置 uptime 为 Duration.zero', () {
      const base = ConnectionHealth(uptime: Duration(minutes: 30));
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final next = ConnectionHealthCalculator.resetUptime(base, ts);
      expect(next.uptime, Duration.zero);
    });

    test('updateUptime 写入 uptime', () {
      const base = ConnectionHealth();
      final next = ConnectionHealthCalculator.updateUptime(
        base,
        const Duration(seconds: 60),
      );
      expect(next.uptime, const Duration(seconds: 60));
    });

    test('resetFailures 清零 consecutiveFailures + 清 lastError + score 回升', () {
      const base = ConnectionHealth(
        consecutiveFailures: 5,
        lastError: (code: 1005, message: 'old'),
        healthScore: 40,
      );
      final next = ConnectionHealthCalculator.resetFailures(base);
      expect(next.consecutiveFailures, 0);
      expect(next.lastError, isNull);
      // score 不依赖 lastError, 只看 failures=0 → 100 - latencyPenalty - 0 - grace
      // base latency=0, notInGrace → 100
      expect(next.healthScore, 100);
    });
  });

  group('ConnectionHealthCalculator.computeHealthScore 边界', () {
    test('全最佳 → 100', () {
      const health = ConnectionHealth();
      expect(ConnectionHealthCalculator.computeHealthScore(health), 100);
    });

    test('latency=0ms → 不扣 latency 分', () {
      const health = ConnectionHealth(latency: Duration.zero);
      expect(ConnectionHealthCalculator.computeHealthScore(health), 100);
    });

    test('latency=100ms → 扣 1 分', () {
      const health = ConnectionHealth(latency: Duration(milliseconds: 100));
      expect(ConnectionHealthCalculator.computeHealthScore(health), 99);
    });

    test('latency=1000ms → 扣 10 分', () {
      const health = ConnectionHealth(latency: Duration(milliseconds: 1000));
      expect(ConnectionHealthCalculator.computeHealthScore(health), 90);
    });

    test('latency=2000ms → 扣 20 分（封顶）', () {
      const health = ConnectionHealth(latency: Duration(milliseconds: 2000));
      expect(ConnectionHealthCalculator.computeHealthScore(health), 80);
    });

    test('latency=5000ms → 仍扣 20 分（封顶）', () {
      const health = ConnectionHealth(latency: Duration(milliseconds: 5000));
      expect(ConnectionHealthCalculator.computeHealthScore(health), 80);
    });

    test('consecutiveFailures=1 → 扣 10 分', () {
      const health = ConnectionHealth(consecutiveFailures: 1);
      expect(ConnectionHealthCalculator.computeHealthScore(health), 90);
    });

    test('consecutiveFailures=10 → 扣 100 → clamp 0', () {
      const health = ConnectionHealth(consecutiveFailures: 10);
      expect(ConnectionHealthCalculator.computeHealthScore(health), 0);
    });

    test('isInGrace → 扣 30 分', () {
      const health = ConnectionHealth(isInGrace: true);
      expect(ConnectionHealthCalculator.computeHealthScore(health), 70);
    });

    test('latency 2000 + failures 8 + grace → -30 → clamp 0', () {
      const health = ConnectionHealth(
        latency: Duration(milliseconds: 2000),
        consecutiveFailures: 8,
        isInGrace: true,
      );
      // 100 - 20 - 80 - 30 = -30 → clamp 0
      expect(ConnectionHealthCalculator.computeHealthScore(health), 0);
    });

    test('混合场景：latency=500 + failures=2 → 100 - 5 - 20 = 75', () {
      const health = ConnectionHealth(
        latency: Duration(milliseconds: 500),
        consecutiveFailures: 2,
      );
      expect(ConnectionHealthCalculator.computeHealthScore(health), 75);
    });

    test('healthScore 上限 = 100 (即使字段全 0)', () {
      const health = ConnectionHealth();
      expect(
        ConnectionHealthCalculator.computeHealthScore(health),
        lessThanOrEqualTo(100),
      );
    });

    test('healthScore 下限 = 0 (极端场景不小于 0)', () {
      const health = ConnectionHealth(
        latency: Duration(milliseconds: 100000),
        consecutiveFailures: 100,
        isInGrace: true,
      );
      expect(
        ConnectionHealthCalculator.computeHealthScore(health),
        greaterThanOrEqualTo(0),
      );
      expect(
        ConnectionHealthCalculator.computeHealthScore(health),
        0,
      );
    });
  });

  group('ConnectionHealthCalculator 链式组合', () {
    test('updateLatency → recordFailure 链式调用结果正确', () {
      const base = ConnectionHealth();
      // latency 100ms → 99
      final step1 = ConnectionHealthCalculator.updateLatency(
        base,
        const Duration(milliseconds: 100),
      );
      expect(step1.healthScore, 99);
      // 再 +1 failure → 99 - 10 = 89
      final step2 = ConnectionHealthCalculator.recordFailure(
        step1,
        (code: 1008, message: 'timeout'),
      );
      expect(step2.healthScore, 89);
      expect(step2.latency, const Duration(milliseconds: 100));
      expect(step2.consecutiveFailures, 1);
    });

    test('incrementReconnect 清零 failures 后 score 回升', () {
      const base = ConnectionHealth(consecutiveFailures: 5, healthScore: 50);
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final next = ConnectionHealthCalculator.incrementReconnect(base, ts);
      expect(next.consecutiveFailures, 0);
      expect(next.healthScore, 100); // score 全满
    });
  });
}