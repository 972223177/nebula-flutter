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

  // ──────────────── Plan 22-04 Task 3: 10 ConnectionHealth 字段验证 ────────────────

  group('Plan 22-04 Task 3: 10 ConnectionHealth 字段验证 (D-11)', () {
    test('字段 1: latency → updateLatency 正确更新 + score 重算', () {
      const base = ConnectionHealth();
      final next = ConnectionHealthCalculator.updateLatency(
        base,
        const Duration(milliseconds: 800),
      );
      expect(next.latency, const Duration(milliseconds: 800));
      // 800ms → penalty 8, score = 92
      expect(next.healthScore, 92);
    });

    test('字段 2: lastHeartbeat → recordHeartbeat 设置时间戳', () {
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      const base = ConnectionHealth();
      final next = ConnectionHealthCalculator.recordHeartbeat(base, ts);
      expect(next.lastHeartbeat, ts);
      expect(next.healthScore, 100); // recordHeartbeat 不重算 score
    });

    test('字段 3: reconnectCount → incrementReconnect 计数 +1', () {
      const base = ConnectionHealth(reconnectCount: 4);
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final next = ConnectionHealthCalculator.incrementReconnect(base, ts);
      expect(next.reconnectCount, 5);
    });

    test('字段 4: uptime → updateUptime / resetUptime 正确切换', () {
      // resetUptime 把 uptime 重置为 zero（连接建立时）
      const base = ConnectionHealth(uptime: Duration(minutes: 30));
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final reset = ConnectionHealthCalculator.resetUptime(base, ts);
      expect(reset.uptime, Duration.zero);

      // updateUptime 写入新的 uptime（每个心跳 tick 调）
      const base2 = ConnectionHealth();
      final updated = ConnectionHealthCalculator.updateUptime(
        base2,
        const Duration(seconds: 120),
      );
      expect(updated.uptime, const Duration(seconds: 120));
    });

    test('字段 5: consecutiveFailures → recordFailure +1 / resetFailures 清零', () {
      const base = ConnectionHealth(consecutiveFailures: 2);
      final next = ConnectionHealthCalculator.recordFailure(
        base,
        (code: 1008, message: 'timeout'),
      );
      expect(next.consecutiveFailures, 3);

      // resetFailures 清零
      final reset = ConnectionHealthCalculator.resetFailures(next);
      expect(reset.consecutiveFailures, 0);

      // incrementReconnect 同时清零 failures
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final reconnected = ConnectionHealthCalculator.incrementReconnect(
        const ConnectionHealth(consecutiveFailures: 7),
        ts,
      );
      expect(reconnected.consecutiveFailures, 0);
    });

    test('字段 6: isInGrace → enterGrace / exitGrace 正确切换', () {
      const base = ConnectionHealth(isInGrace: false);
      final until = DateTime.fromMillisecondsSinceEpoch(1800000000000);
      final inGrace = ConnectionHealthCalculator.enterGrace(base, until);
      expect(inGrace.isInGrace, isTrue);

      final outOfGrace = ConnectionHealthCalculator.exitGrace(inGrace);
      expect(outOfGrace.isInGrace, isFalse);
    });

    test('字段 7: lastReconnectAt → incrementReconnect 设置时间戳', () {
      const base = ConnectionHealth(lastReconnectAt: null);
      final ts = DateTime.fromMillisecondsSinceEpoch(1750000000000);
      final next = ConnectionHealthCalculator.incrementReconnect(base, ts);
      expect(next.lastReconnectAt, ts);
    });

    test('字段 8: lastError → recordFailure 保留 code + message', () {
      const base = ConnectionHealth();
      final next = ConnectionHealthCalculator.recordFailure(
        base,
        (code: 1101, message: 'Token invalid'),
      );
      expect(next.lastError?.code, 1101);
      expect(next.lastError?.message, 'Token invalid');
    });

    test('字段 9: healthScore → 根据 latency / failures / grace 重新计算', () {
      // latency 100ms + failures=1 → 100 - 1 - 10 = 89
      final updated = ConnectionHealthCalculator.updateLatency(
        const ConnectionHealth(),
        const Duration(milliseconds: 100),
      );
      final failed = ConnectionHealthCalculator.recordFailure(
        updated,
        (code: 1008, message: 'timeout'),
      );
      expect(failed.healthScore, 89);
    });

    test('字段 10: isAuthExpired → markAuthExpired / markAuthValid 切换', () {
      const base = ConnectionHealth(isAuthExpired: false);
      final expired = ConnectionHealthCalculator.markAuthExpired(base);
      expect(expired.isAuthExpired, isTrue);

      final valid = ConnectionHealthCalculator.markAuthValid(expired);
      expect(valid.isAuthExpired, isFalse);
    });
  });

  // ──────────────── Plan 22-04 Task 4: healthScore 8 边界条件 ────────────────

  group('Plan 22-04 Task 4: healthScore 8 边界条件', () {
    test('边界 1: latency=0 + failures=0 + isInGrace=false → score=100', () {
      const health = ConnectionHealth();
      expect(ConnectionHealthCalculator.computeHealthScore(health), 100);
    });

    test('边界 2: latency=100ms + failures=0 → score=99', () {
      const health = ConnectionHealth(latency: Duration(milliseconds: 100));
      expect(ConnectionHealthCalculator.computeHealthScore(health), 99);
    });

    test('边界 3: latency=3000ms + failures=0 → score=80 (clamp 20)', () {
      // 3000ms/100 = 30, clamp(0, 20) = 20 → 100 - 20 = 80
      const health = ConnectionHealth(latency: Duration(milliseconds: 3000));
      expect(ConnectionHealthCalculator.computeHealthScore(health), 80);
    });

    test('边界 4: latency=10000ms + failures=5 → score=30', () {
      // 10000ms/100 = 100, clamp(0, 20) = 20
      // failures=5 → 50 分
      // 100 - 20 - 50 = 30
      const health = ConnectionHealth(
        latency: Duration(milliseconds: 10000),
        consecutiveFailures: 5,
      );
      expect(ConnectionHealthCalculator.computeHealthScore(health), 30);
    });

    test('边界 5: latency=0 + failures=10 → score=0 (clamp 下限)', () {
      // latency penalty = 0, failures=10 → 100 → 100 - 0 - 100 = 0 (clamp)
      const health = ConnectionHealth(
        latency: Duration.zero,
        consecutiveFailures: 10,
      );
      expect(ConnectionHealthCalculator.computeHealthScore(health), 0);
    });

    test('边界 6: latency=0 + failures=0 + isInGrace=true → score=70', () {
      // 100 - 0 - 0 - 30 = 70
      const health = ConnectionHealth(isInGrace: true);
      expect(ConnectionHealthCalculator.computeHealthScore(health), 70);
    });

    test('边界 7: 所有最差条件 → score=0 (clamp 下限)', () {
      // latency 10000 + failures=20 + grace → 100 - 20 - 200 - 30 = -150 → clamp 0
      const health = ConnectionHealth(
        latency: Duration(milliseconds: 10000),
        consecutiveFailures: 20,
        isInGrace: true,
      );
      expect(ConnectionHealthCalculator.computeHealthScore(health), 0);
    });

    test('边界 8: 所有最佳条件 → score=100', () {
      // 所有惩罚项均为 0 → 100
      const health = ConnectionHealth(
        latency: Duration.zero,
        consecutiveFailures: 0,
        isInGrace: false,
      );
      expect(ConnectionHealthCalculator.computeHealthScore(health), 100);
    });
  });
}