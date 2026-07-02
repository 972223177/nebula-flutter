import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';

void main() {
  group('CancelToken', () {
    test('初始未取消', () {
      final token = CancelToken();
      expect(token.isCancelled, isFalse);
    });

    test('cancel 后 isCancelled == true', () {
      final token = CancelToken();
      token.cancel();
      expect(token.isCancelled, isTrue);
    });

    test('cancel 幂等：多次调用安全', () {
      final token = CancelToken();
      token.cancel();
      token.cancel();
      token.cancel();
      expect(token.isCancelled, isTrue);
    });

    test('whenCancel 在 cancel 前不触发', () async {
      final token = CancelToken();
      var triggered = false;
      // 监听但暂不 await
      final future = token.whenCancel.then((_) {
        triggered = true;
      });
      // 等待一个 microtask，验证未触发
      await Future<void>.delayed(Duration.zero);
      expect(triggered, isFalse);
      // 显式消费 future（避免 unawaited 警告）
      expect(future, isNotNull);
    });

    test('whenCancel 在 cancel 后触发', () async {
      final token = CancelToken();
      var triggered = false;
      final future = token.whenCancel.then((_) {
        triggered = true;
      });
      token.cancel();
      await future;
      expect(triggered, isTrue);
    });

    test('whenCancel 不会抛错（cancel 路径是 complete）', () async {
      final token = CancelToken();
      final future = token.whenCancel;
      token.cancel();
      // future 应正常 resolve，不应抛
      await future;
      // 通过
    });

    test('独立 token 之间互不影响', () {
      final t1 = CancelToken();
      final t2 = CancelToken();
      t1.cancel();
      expect(t1.isCancelled, isTrue);
      expect(t2.isCancelled, isFalse);
    });

    test('cancel 后 await whenCancel 立即完成', () async {
      final token = CancelToken();
      token.cancel();
      // 不会 hang，应立即完成
      await token.whenCancel.timeout(const Duration(seconds: 1));
    });
  });
}
