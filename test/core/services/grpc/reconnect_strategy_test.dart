import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_strategy.dart';

void main() {
  group('ReconnectStrategy', () {
    late ReconnectStrategy s;

    setUp(() => s = ReconnectStrategy());

    test('初始状态：wasRetrying=false', () {
      expect(s.wasRetrying, false);
    });

    test('scheduleDelay 首次返回 1s', () {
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
      s.onAttempt(); // 5 → 翻倍上限 30s
      expect(s.scheduleDelay(), 30);
      s.onAttempt(); // 6 → 维持封顶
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
      // 立即再次 startGrace 应能启动新的
      expect(s.startGrace(() => called++), false);
    });
  });
}
