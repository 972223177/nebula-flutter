import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';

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
      if (cancelToken.isCancelled) return -1;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return 1;
  }
}

final _provider = NotifierProvider<_TestNotifier, _TestState>(_TestNotifier.new);

/// 用于验证 rebuild 不取消在途 token。scopedBuild 监听 [_trigProvider]，
/// 并捕获首次 build 的 token 供断言。
class _RebuildState {
  const _RebuildState();
}

class _RebuildNotifier extends Notifier<_RebuildState> with CancelScope<_RebuildState> {
  CancelToken? capturedToken;

  @override
  _RebuildState scopedBuild() {
    capturedToken ??= cancelToken;
    ref.watch(_trigProvider);
    return const _RebuildState();
  }
}

final _rebuildProvider =
    NotifierProvider<_RebuildNotifier, _RebuildState>(_RebuildNotifier.new);

class _TrigNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final _trigProvider = NotifierProvider<_TrigNotifier, int>(_TrigNotifier.new);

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

    test('容器 dispose 后 cancelToken 标记为 cancelled', () async {
      // capture 引用：dispose 后访问 cancelToken getter 仍工作（field 引用）
      final token = notifier.cancelToken;
      expect(token.isCancelled, isFalse);
      container.dispose();
      // 取消延迟到 microtask（兼容 Riverpod 3.x rebuild→onDispose 语义），
      // 需 pump 一个 microtask 后才真正置位。
      await Future<void>.delayed(Duration.zero);
      expect(token.isCancelled, isTrue);
    });

    test('rebuild 不取消上一代际在途 token(B 修复)', () async {
      final c = ProviderContainer();
      final n = c.read(_rebuildProvider.notifier);
      final firstToken = n.capturedToken!;
      expect(firstToken.isCancelled, isFalse);

      // 改变依赖触发 rebuild（Riverpod 3.x 会先 onDispose 上一代际）。
      c.read(_trigProvider.notifier).bump();
      c.read(_rebuildProvider);

      // rebuild 后上一代际 token 不应被取消（延迟取消被新 build 撤销）。
      expect(firstToken.isCancelled, isFalse);
      // 让排程的 microtask 跑完，确认它确实没有取消旧 token。
      await Future<void>.delayed(Duration.zero);
      expect(firstToken.isCancelled, isFalse);

      c.dispose();
    });

    test('最终 dispose 仍会取消当前 token', () async {
      final c = ProviderContainer();
      final n = c.read(_rebuildProvider.notifier);
      final token = n.capturedToken!;
      c.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(token.isCancelled, isTrue);
    });
  });
}

