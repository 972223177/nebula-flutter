// ConnectionMetrics 值对象单元测试（Phase 27 D-05）。
//
// 覆盖：
// - initial 常量为全 0
// - copyWith 仅改指定字段
// - ==/hashCode/toString 正确性
// - 不同字段不等

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';

void main() {
  group('ConnectionMetrics', () {
    test('initial 常量为全 0', () {
      const m = ConnectionMetrics.initial;
      expect(m.totalReconnects, 0);
      expect(m.lastRtt, Duration.zero);
      expect(m.avgRtt, Duration.zero);
      expect(m.backoffHits, 0);
      expect(m.pendingPoolSize, 0);
      expect(m.bufferSize, 0);
      expect(m.uptime, Duration.zero);
    });

    test('默认构造器等同 initial', () {
      const m = ConnectionMetrics();
      expect(m, ConnectionMetrics.initial);
      expect(m.hashCode, ConnectionMetrics.initial.hashCode);
    });

    test('copyWith 仅改指定字段', () {
      const base = ConnectionMetrics(
        totalReconnects: 3,
        lastRtt: Duration(milliseconds: 50),
        avgRtt: Duration(milliseconds: 45),
        backoffHits: 1,
        pendingPoolSize: 7,
        bufferSize: 4,
        uptime: Duration(minutes: 5),
      );
      final updated = base.copyWith(pendingPoolSize: 10);

      // 改动字段
      expect(updated.pendingPoolSize, 10);
      // 未传字段保持
      expect(updated.totalReconnects, 3);
      expect(updated.lastRtt, const Duration(milliseconds: 50));
      expect(updated.avgRtt, const Duration(milliseconds: 45));
      expect(updated.backoffHits, 1);
      expect(updated.bufferSize, 4);
      expect(updated.uptime, const Duration(minutes: 5));
    });

    test('== + hashCode 字段值相同返回 true', () {
      const a = ConnectionMetrics(
        totalReconnects: 2,
        lastRtt: Duration(milliseconds: 30),
        pendingPoolSize: 5,
      );
      final b = a.copyWith();
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('== 任一字段不同返回 false', () {
      const a = ConnectionMetrics(totalReconnects: 2);
      final b = a.copyWith(totalReconnects: 3);
      expect(a == b, isFalse);
      expect(a.hashCode == b.hashCode, isFalse);
    });

    test('toString 包含全部 7 个字段', () {
      const m = ConnectionMetrics(
        totalReconnects: 2,
        lastRtt: Duration(milliseconds: 30),
        avgRtt: Duration(milliseconds: 25),
        backoffHits: 1,
        pendingPoolSize: 3,
        bufferSize: 7,
        uptime: Duration(seconds: 90),
      );
      final s = m.toString();
      expect(s, contains('reconnects=2'));
      expect(s, contains('lastRtt=30ms'));
      expect(s, contains('avgRtt=25ms'));
      expect(s, contains('backoffHits=1'));
      expect(s, contains('pool=3'));
      expect(s, contains('buffer=7'));
      expect(s, contains('uptime=90s'));
    });
  });
}
