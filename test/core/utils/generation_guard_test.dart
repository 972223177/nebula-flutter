import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/utils/generation_guard.dart';

void main() {
  group('GenerationGuard 单调代次守卫', () {
    test('next 后 isStale 应 为 false（捕获代次仍最新）', () {
      final guard = GenerationGuard();

      final gen = guard.next();

      expect(guard.isStale(gen), isFalse);
    });

    test('后续 next 应 使先前捕获过期', () {
      final guard = GenerationGuard();

      final gen1 = guard.next();
      final gen2 = guard.next();

      expect(guard.isStale(gen1), isTrue, reason: 'gen1 被更新的 gen2 取代');
      expect(guard.isStale(gen2), isFalse);
    });

    test('invalidate 应 使所有在途代次立即过期', () {
      final guard = GenerationGuard();
      final inFlight = guard.next();

      guard.invalidate();

      expect(guard.isStale(inFlight), isTrue, reason: '生命周期事件（登出/重置）后，'
          '在途结果必须丢弃');
      expect(inFlight, isNot(equals(0)));
    });

    test('捕获值应单调递增（时序语义：更大者更晚发生）', () {
      final guard = GenerationGuard();

      final gen1 = guard.next();
      final gen2 = guard.next();
      final gen3 = guard.invalidate();

      expect(gen1, 1);
      expect(gen2, 2);
      expect(gen3, 3);
    });

    test('invalidate 后再次 next 应 重新有效（新周期）', () {
      final guard = GenerationGuard();
      guard.next();
      guard.invalidate(); // 登出

      final renewed = guard.next(); // 重新登录后发起新操作

      expect(guard.isStale(renewed), isFalse);
    });
  });
}
