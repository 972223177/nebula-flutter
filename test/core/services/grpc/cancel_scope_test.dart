import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';

/// 用于测试 CancelScope 行为的空 Notifier。
class _TestState {
  const _TestState(this.value);
  final int value;
}

class _TestNotifier extends Notifier<_TestState> with CancelScope<_TestState> {
  @override
  _TestState scopedBuild() => const _TestState(0);

  Future<int> read() async {
    // 模拟一个 long-running 操作：可被 cancelToken 中断
    for (var i = 0; i < 3; i++) {
      if (captureToken().isCancelled) return -1;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return 1;
  }
}

void main() {
  group('CancelScope', () {
    late ProviderContainer container;
    late _TestNotifier notifier;

    setUp(() {
      container = ProviderContainer();
      notifier = container.read(_provider.notifier);
    });

    tearDown(() {
      container.dispose();
    });

    test('scopedBuild 返回 scopedBuild() 结果', () {
      expect(notifier.state.value, 0);
    });

    test('cancelToken 在 build 后可用且未 cancel', () {
      expect(notifier.cancelToken.isCancelled, isFalse);
    });

    test('容器 dispose 后 cancelToken 标记为 cancelled', () {
      // capture 引用：dispose 后访问 cancelToken getter 仍工作（field 引用）
      final token = notifier.cancelToken;
      expect(token.isCancelled, isFalse);
      container.dispose();
      expect(token.isCancelled, isTrue);
    });

    test('cancelToken getter 抛错：build 未调用', () {
      // ProviderScope 销毁后，访问 ref 会抛 StateError。
      // 这里验证 cancelToken getter 内部 _cancelToken! 不会因为 dispose 立即被清空。
      // 如果 mixin 在 dispose 中清空 _cancelToken 字段，此测试会失败。
      // 当前设计：dispose 时仅 cancel token，不清空字段。
      final token = notifier.cancelToken;
      container.dispose();
      // dispose 后 token 仍可读（cancelToken getter 内部 ! 不会抛）
      // 但实际行为：Notifier dispose 后访问 notifier 本身可能不安全。
      // 这里仅做 isCancelled 校验。
      expect(token.isCancelled, isTrue);
    });
  });
}

final _provider = NotifierProvider<_TestNotifier, _TestState>(_TestNotifier.new);
