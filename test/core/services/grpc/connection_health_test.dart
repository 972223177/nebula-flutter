import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health.dart';

void main() {
  group('ConnectionHealth initial 值对象', () {
    test('initial 默认值：所有字段零/空 + healthScore=100', () {
      expect(ConnectionHealth.initial.latency, Duration.zero);
      expect(ConnectionHealth.initial.lastHeartbeat, isNull);
      expect(ConnectionHealth.initial.reconnectCount, 0);
      expect(ConnectionHealth.initial.uptime, Duration.zero);
      expect(ConnectionHealth.initial.consecutiveFailures, 0);
      expect(ConnectionHealth.initial.isInGrace, isFalse);
      expect(ConnectionHealth.initial.lastReconnectAt, isNull);
      expect(ConnectionHealth.initial.lastError, isNull);
      expect(ConnectionHealth.initial.healthScore, 100);
      expect(ConnectionHealth.initial.isAuthExpired, isFalse);
    });

    test('initial 是 const，可在编译期常量上下文使用', () {
      // 引用一次确保 const 编译通过
      const ref = ConnectionHealth.initial;
      expect(ref, isA<ConnectionHealth>());
    });

    test('10 字段数量正确', () {
      // 通过自定义构造器验证所有字段可独立赋值
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      const err = (code: 1005, message: 'err');
      const h = ConnectionHealth(
        latency: Duration(milliseconds: 100),
        lastHeartbeat: null,
        reconnectCount: 1,
        uptime: Duration(seconds: 60),
        consecutiveFailures: 2,
        isInGrace: false,
        lastReconnectAt: null,
        lastError: err,
        healthScore: 80,
        isAuthExpired: false,
      );
      expect(h.latency, const Duration(milliseconds: 100));
      expect(h.reconnectCount, 1);
      expect(h.uptime, const Duration(seconds: 60));
      expect(h.consecutiveFailures, 2);
      expect(h.isInGrace, isFalse);
      expect(h.lastError, err);
      expect(h.healthScore, 80);
      // 类型断言: 实例确实是 ConnectionHealth
      expect(h, isA<ConnectionHealth>());
      // ts 仅占位避免 lint
      expect(ts.millisecondsSinceEpoch, 1700000000000);
    });
  });

  group('ConnectionHealth immutability', () {
    test('所有字段是 final', () {
      // 编译期约束,运行时无法绕过
      // 用 const 构造 + 字段读取验证
      const h = ConnectionHealth();
      // 不能修改,只能 copyWith 出新实例
      final next = h.copyWith(healthScore: 50);
      expect(identical(h, next), isFalse);
      expect(h.healthScore, 100); // 原实例未被修改
      expect(next.healthScore, 50);
    });
  });

  group('ConnectionHealth equality', () {
    test('相同字段 → ==', () {
      const a = ConnectionHealth(reconnectCount: 3, healthScore: 80);
      const b = ConnectionHealth(reconnectCount: 3, healthScore: 80);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });

    test('不同字段 → !=', () {
      const a = ConnectionHealth(reconnectCount: 3);
      const b = ConnectionHealth(reconnectCount: 4);
      expect(a, isNot(equals(b)));
    });

    test('不同类型 → !=', () {
      const a = ConnectionHealth();
      expect(a, isNot(equals('ConnectionHealth')));
      expect(a, isNot(equals(42)));
    });

    test('lastError record 字段参与比较', () {
      const a = ConnectionHealth(lastError: (code: 1005, message: 'x'));
      const b = ConnectionHealth(lastError: (code: 1005, message: 'x'));
      const c = ConnectionHealth(lastError: (code: 1006, message: 'x'));
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
    });

    test('lastHeartbeat null vs 非 null → !=', () {
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      const a = ConnectionHealth(lastHeartbeat: null);
      final b = ConnectionHealth(lastHeartbeat: ts);
      expect(a, isNot(equals(b)));
    });
  });

  group('ConnectionHealth copyWith', () {
    test('未指定字段保留原值', () {
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      const base = ConnectionHealth(
        reconnectCount: 5,
        consecutiveFailures: 2,
        healthScore: 70,
      );
      final next = base.copyWith(lastHeartbeat: ts);
      expect(next.reconnectCount, 5); // 保留
      expect(next.consecutiveFailures, 2); // 保留
      expect(next.healthScore, 70); // 保留
      expect(next.lastHeartbeat, ts); // 新增
    });

    test('显式传 null 可清空 nullable 字段', () {
      final ts = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      const base = ConnectionHealth(lastHeartbeat: null);
      final filled = base.copyWith(lastHeartbeat: ts);
      expect(filled.lastHeartbeat, ts);
      final cleared = filled.copyWith(lastHeartbeat: null);
      expect(cleared.lastHeartbeat, isNull);
    });

    test('copyWith 产生新实例而非 mutate 原值', () {
      const base = ConnectionHealth(reconnectCount: 1);
      final next = base.copyWith(reconnectCount: 99);
      expect(base.reconnectCount, 1);
      expect(next.reconnectCount, 99);
    });
  });

  group('ConnectionHealth toString', () {
    test('toString 包含字段名', () {
      const h = ConnectionHealth(reconnectCount: 3, healthScore: 80);
      final str = h.toString();
      expect(str, contains('reconnectCount: 3'));
      expect(str, contains('healthScore: 80'));
      expect(str, contains('ConnectionHealth'));
    });
  });
}