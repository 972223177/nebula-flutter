import 'dart:async';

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

    test('dispose 后多 caller 排队应全部 reject 而不死锁', () async {
      // 回归测试：3 个 caller 排队 + dispose 不应导致后续 caller 永久阻塞。
      // 旧实现中 completer 在 disposed 检查抛出时未被 complete，下一个 wait 在
      // `await completer.future` 永远挂起 → 锁泄漏。

      final gateA = Completer<void>();
      final errors = <Object>[];

      // A 占用锁
      final aStarted = Completer<void>();
      final futureA = lock.synchronized<void>(() async {
        aStarted.complete();
        await gateA.future;
      });

      // 等 A 进入临界区
      await aStarted.future;

      // B、C 进入排队（await completer_A.future）
      Future<void> futureB() async {
        try {
          await lock.synchronized(() async {
            fail('B 应被 reject，不应执行 fn');
          });
        } catch (e) {
          errors.add(e);
        }
      }

      Future<void> futureC() async {
        try {
          await lock.synchronized(() async {
            fail('C 应被 reject，不应执行 fn');
          });
        } catch (e) {
          errors.add(e);
        }
      }

      futureB();
      futureC();

      // 让 B、C 完成入队（设置 _last、await prev）
      await Future<void>.delayed(Duration.zero);

      // dispose 在多 caller 排队时触发
      lock.dispose();

      // 释放 A → finally complete completer_A → B 醒来 → disposed 检查抛 StateError
      // → finally complete completer_B → C 醒来 → 同理抛 StateError
      gateA.complete();

      await futureA;

      // 等待 B/C reject 完成；用 timeout 兜底以证明不死锁
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 所有 caller 应被 reject
      expect(errors, hasLength(2),
          reason: 'B 和 C 必须都被 reject，而非永久阻塞');
      expect(errors.every((e) => e is StateError), isTrue,
          reason: '每个排队 caller 都应抛 StateError');
    });

    test('dispose 在 caller 进入临界区前触发应让下一个 caller 立即 reject', () async {
      // 回归测试：B 排队等待 A，A 因 dispose 而 throw → B 必须被唤醒 reject，
      // 而非永久挂在 completer_A.future。

      final aStarted = Completer<void>();
      final aFinishedCompleter = Completer<void>();
      Object? bError;

      // A 进入临界区（卡住不返回）
      Future<void> futureA() async {
        await lock.synchronized<void>(() async {
          aStarted.complete();
          await aFinishedCompleter.future;
        });
      }

      // 启动 A，但不 await（让它在后台跑）
      // ignore: unawaited_futures
      futureA();

      await aStarted.future;

      // B 排队
      Future<void> futureB() async {
        try {
          await lock.synchronized(() async {
            fail('B 不应执行 fn');
          });
        } catch (e) {
          bError = e;
        }
      }

      // 启动 B
      // ignore: unawaited_futures
      futureB();

      // dispose 触发前完成入队
      await Future<void>.delayed(Duration.zero);
      lock.dispose();

      // 释放 A → completer_A.complete() → B 醒来 → disposed 检查抛 StateError
      aFinishedCompleter.complete();

      // 等待 B 完成
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bError, isA<StateError>(),
          reason: 'B 必须被 reject 而非永久阻塞');
    });
  });
}
