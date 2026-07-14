import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/utils/exit_double_back_guard.dart';

/// 用可控时钟驱动守卫，避免真实 sleep。
class FakeClock {
  DateTime _now = DateTime(2026, 1, 1);
  DateTime call() => _now;
  void advance(Duration d) => _now = _now.add(d);
}

void main() {
  group('ExitDoubleBackGuard', () {
    late FakeClock clock;
    late ExitDoubleBackGuard guard;

    setUp(() {
      clock = FakeClock();
      guard = ExitDoubleBackGuard(clock: clock.call);
    });

    test('首次调用 应 返回 false（仅提示，不退出）', () {
      expect(guard.shouldExit(), isFalse);
    });

    test('窗口期内再次调用 应 返回 true（退出）', () {
      expect(guard.shouldExit(), isFalse);
      expect(guard.shouldExit(), isTrue);
    });

    test('超过窗口期再次调用 应 重新计时返回 false', () {
      expect(guard.shouldExit(), isFalse);
      clock.advance(const Duration(seconds: 3));
      expect(guard.shouldExit(), isFalse);
      expect(guard.shouldExit(), isTrue);
    });

    test('窗口边界恰好等于 timeout 应 视为仍在窗口内返回 true', () {
      expect(guard.shouldExit(), isFalse);
      clock.advance(const Duration(seconds: 2)); // 恰好等于 timeout（> 才重置）
      expect(guard.shouldExit(), isTrue);
      expect(guard.shouldExit(), isFalse); // 退出后清空计时，下次重新计时
    });

    test('reset 清空计时后首次调用 应 返回 false', () {
      expect(guard.shouldExit(), isFalse);
      expect(guard.shouldExit(), isTrue);
      guard.reset();
      expect(guard.shouldExit(), isFalse);
    });
  });
}
