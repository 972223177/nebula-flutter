import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_strategy.dart';

/// 测试用 Random：始终返回固定值（0.5 = 无抖动，0.0 = 最小抖动，1.0 = 最大抖动）。
class _FixedRandom implements Random {
  final double _value;
  _FixedRandom(this._value);

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  // connectivity_plus 需要 Flutter binding 初始化才能使用平台通道
  TestWidgetsFlutterBinding.ensureInitialized();
  group('ReconnectStrategy', () {
    late ReconnectStrategy s;

    /// 注入 _FixedRandom(0.5) 使 jitter factor = 1.0（无抖动），
    /// 现有确定性断言 (1, 2, 4, 8, 16, 30) 保持不变。
    setUp(() => s = ReconnectStrategy(random: _FixedRandom(0.5)));

    tearDown(() => s.dispose());

    test('初始状态：wasRetrying=false', () {
      expect(s.wasRetrying, false);
    });

    test('scheduleDelay 首次返回 1s（jitter=0.5 -> factor=1.0）', () {
      expect(s.scheduleDelay(), 1);
    });

    test('onAttempt 递增 _retryCount，下次 delay 翻倍', () {
      s.onAttempt(); // 1
      expect(s.wasRetrying, true);
      expect(s.scheduleDelay(), 2);
      s.onAttempt(); // 2
      expect(s.scheduleDelay(), 4);
      s.onAttempt(); // 3
      expect(s.scheduleDelay(), 8);
      s.onAttempt(); // 4
      expect(s.scheduleDelay(), 16);
    });

    test('onAttempt 4 次内 delay 翻倍，5 次起封顶 30s', () {
      s.onAttempt(); // 1
      expect(s.wasRetrying, true);
      expect(s.scheduleDelay(), 2);
      s.onAttempt(); // 2
      expect(s.scheduleDelay(), 4);
      s.onAttempt(); // 3
      expect(s.scheduleDelay(), 8);
      s.onAttempt(); // 4
      expect(s.scheduleDelay(), 16);
      s.onAttempt(); // 5 -> 翻倍上限 30s
      expect(s.scheduleDelay(), 30);
      s.onAttempt(); // 6 -> 维持封顶
      expect(s.scheduleDelay(), 30);
    });

    test('reset 清零所有计数器', () {
      s.onAttempt();
      s.onAttempt();
      s.reset();
      expect(s.wasRetrying, false);
      expect(s.scheduleDelay(), 1);
    });

    test('onConnected 首次连接不清零', () {
      s.onConnected();
      expect(s.wasRetrying, false);
    });

    test('onConnected 重连后清零', () {
      s.onAttempt();
      s.onAttempt();
      s.onConnected();
      expect(s.wasRetrying, false);
      expect(s.scheduleDelay(), 1);
    });

    test('连续失败达 fatal 阈值(10)后被阻止', () {
      for (var i = 0; i < 10; i++) {
        s.onAttempt();
      }
      expect(s.scheduleDelay(), -1); // fatal 阻止
    });

    test('reset 解除 fatal 阻止', () {
      for (var i = 0; i < 10; i++) {
        s.onAttempt();
      }
      expect(s.scheduleDelay(), -1);
      s.reset();
      expect(s.scheduleDelay(), 1);
    });

    test('startGrace 首次返回 false，再次返回 true', () {
      var called = 0;
      expect(s.startGrace(() => called++), false);
      expect(s.startGrace(() => called++), true);
    });

    test('cancelGrace 取消宽限期', () {
      var called = 0;
      s.startGrace(() => called++);
      s.cancelGrace();
      expect(s.startGrace(() => called++), false);
    });
  });

  // ── Jitter ±25% (D-01/D-02) ──

  group('jitter ±25%', () {
    test('nextDouble=0.0 -> 最小抖动 (base × 0.75)', () {
      final s = ReconnectStrategy(random: _FixedRandom(0.0));
      // retry 0, base=1, jitter=1+(0.0*0.5-0.25)=0.75, delay=1*0.75=0.75 -> round=1
      expect(s.scheduleDelay(), 1);
      s.dispose();
    });

    test('nextDouble=1.0 -> 最大抖动 (base × 1.25)', () {
      final s = ReconnectStrategy(random: _FixedRandom(1.0));
      // retry 0, base=1, jitter=1+(1.0*0.5-0.25)=1.25, delay=1*1.25=1.25 -> round=1
      expect(s.scheduleDelay(), 1);
      s.dispose();
    });

    test('nextDouble=0.0 retry 2 -> base=4 × 0.75 = 3', () {
      final s = ReconnectStrategy(random: _FixedRandom(0.0));
      s.onAttempt();
      s.onAttempt();
      expect(s.scheduleDelay(), 3); // 4 * 0.75 = 3
      s.dispose();
    });

    test('nextDouble=1.0 retry 2 -> base=4 × 1.25 = 5', () {
      final s = ReconnectStrategy(random: _FixedRandom(1.0));
      s.onAttempt();
      s.onAttempt();
      expect(s.scheduleDelay(), 5); // 4 * 1.25 = 5
      s.dispose();
    });

    test('isBlocked 时 scheduleDelay 仍返回 -1（不受 jitter 影响）', () {
      final s = ReconnectStrategy(random: _FixedRandom(1.0));
      for (var i = 0; i < 10; i++) {
        s.onAttempt();
      }
      expect(s.scheduleDelay(), -1);
      s.dispose();
    });
  });

  // ── 网络监听 (D-04~D-06) ──

  group('connectivity_plus', () {
    test('isOnline 初始为 true', () {
      final s = ReconnectStrategy(random: _FixedRandom(0.5));
      expect(s.isOnline, true);
      s.dispose();
    });

    test('currentRetryCount / hourlyRetryCount 公开 getter', () {
      final s = ReconnectStrategy(random: _FixedRandom(0.5));
      expect(s.currentRetryCount, 0);
      expect(s.hourlyRetryCount, 0);
      s.onAttempt();
      expect(s.currentRetryCount, 1);
      expect(s.hourlyRetryCount, 1);
      s.dispose();
    });
  });
}
