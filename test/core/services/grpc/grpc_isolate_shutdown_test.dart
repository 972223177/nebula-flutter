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
}
