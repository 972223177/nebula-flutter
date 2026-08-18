import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';

void main() {
  group('guardedAwait', () {
    final log = const NebulaLogger('test');

    test('底层 future 挂死时按时返回（不阻塞调用方）', () async {
      final sw = Stopwatch()..start();
      await guardedAwait(
        () => Completer<void>().future, // 永不完成
        const Duration(milliseconds: 200),
        log,
      );
      sw.stop();
      // 必须在超时后不久返回，绝不能无限挂起。
      expect(sw.elapsedMilliseconds, lessThan(800));
    });

    test('底层 future 抛异常时吞掉、正常返回', () async {
      await guardedAwait(
        () => Future.error('boom'),
        const Duration(seconds: 1),
        log,
      );
      // 无异常抛出即断言通过。
    });

    test('正常完成时原样执行', () async {
      var ran = false;
      await guardedAwait(
        () async {
          ran = true;
        },
        const Duration(seconds: 1),
        log,
      );
      expect(ran, isTrue);
    });
  });

  group('cleanupStep', () {
    final log = const NebulaLogger('test');

    test('单步异常不中断、不向外抛出', () async {
      // 模拟 subscription.cancel() 抛异常，cleanupStep 应吞掉、正常返回。
      await cleanupStep(
        '测试步骤',
        () => Future.error(StateError('boom')),
        log,
      );
      // 无异常抛出即断言通过。
    });

    test('正常完成时原样执行', () async {
      var ran = false;
      await cleanupStep(
        '测试步骤',
        () async {
          ran = true;
        },
        log,
      );
      expect(ran, isTrue);
    });

    test('链式调用：前一步异常不影响后续步骤执行', () async {
      // 验证 L2 设计意图：cleanup 内多个 await，单个抛异常不中断后续。
      var secondRan = false;
      await cleanupStep(
        '第一步',
        () => Future.error(StateError('first boom')),
        log,
      );
      await cleanupStep(
        '第二步',
        () async {
          secondRan = true;
        },
        log,
      );
      expect(secondRan, isTrue);
    });
  });
}
