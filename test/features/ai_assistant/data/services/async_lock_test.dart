import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/async_lock.dart';

void main() {
  group('AsyncLock', () {
    late AsyncLock lock;

    setUp(() {
      lock = AsyncLock();
    });

    tearDown(() {
      lock.dispose();
    });

    test('synchronized 应顺序执行', () async {
      final order = <int>[];

      await Future.wait([
        lock.synchronized(
          () async {
            order.add(0);
            await Future<void>.delayed(const Duration(milliseconds: 50));
            order.add(1);
          },
        ),
        lock.synchronized(
          () async {
            order.add(2);
            await Future<void>.delayed(const Duration(milliseconds: 10));
            order.add(3);
          },
        ),
        lock.synchronized(
          () async {
            order.add(4);
            order.add(5);
          },
        ),
      ]);

      // 必须按 0-1-2-3-4-5 顺序执行
      expect(order, equals([0, 1, 2, 3, 4, 5]));
    });

    test('synchronized 应返回函数返回值', () async {
      final result = await lock.synchronized(() async {
        await Future<void>.delayed(Duration.zero);
        return 42;
      });

      expect(result, equals(42));
    });

    test('synchronized 内部异常应正常传播', () async {
      expect(
        () => lock.synchronized(
          () async {
            throw Exception('test error');
          },
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('异常不应阻塞后续调用', () async {
      // 第一个调用抛异常
      try {
        await lock.synchronized(() async {
          throw Exception('ignored');
        });
      } on Exception {
        // 异常按预期传播
      }

      // 后续调用应能正常执行
      final result = await lock.synchronized(() async => '后续调用成功');
      expect(result, equals('后续调用成功'));
    });

    test('dispose 后调用 synchronized 应抛 StateError', () async {
      lock.dispose();

      expect(
        () => lock.synchronized(() async => 'test'),
        throwsA(isA<StateError>()),
      );
    });

    test('dispose 后新的 synchronized 调用应 reject', () async {
      // 先持锁（不 await，让它在后台运行）
      final heldLock = lock.synchronized(() async {
        await Future<void>.delayed(const Duration(seconds: 10));
      });
      // 忽略它的错误
      heldLock.catchError((_) {});

      await Future<void>.delayed(const Duration(milliseconds: 10));
      lock.dispose(); // 已持锁状态下 dispose

      // 新的调用应被拒绝（排队的在 acquire 阶段 reject）
      expect(
        () => lock.synchronized(() async => 'new'),
        throwsA(isA<StateError>()),
      );
    });

    test('多次 dispose 应安全', () {
      lock.dispose();
      lock.dispose();
      // 不抛异常即通过
    });
  });
}
