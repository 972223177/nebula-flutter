import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';

/// 记录 dispose 是否被调用的可观测 manager（验证 releaseResources 委托）。
final class _SpyLocalLlmResourceManager implements LocalLlmResourceManager {
  bool disposed = false;

  @override
  Future<void> dispose() async => disposed = true;

  // 本地资源接口其余方法本地推理未用到，留空实现。
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 不触发任何真实引擎的 Fake 通道。
final class _FakeChannel implements InferenceChannel {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('LlamadartRuntime.releaseResources（本地释放委托）', () {
    test('注入 resourceManager 时 releaseResources 应委托其 dispose', () async {
      final spy = _SpyLocalLlmResourceManager();
      final runtime = LlamadartRuntime(_FakeChannel(), resourceManager: spy);
      await runtime.releaseResources();
      expect(spy.disposed, isTrue);
    });

    test('未注入 resourceManager 时 releaseResources 退化为 noop（不抛错）', () async {
      final runtime = LlamadartRuntime(_FakeChannel());
      expect(() => runtime.releaseResources(), returnsNormally);
    });

    test('isLocal 为 true（本地端点元数据契约）', () {
      final runtime = LlamadartRuntime(_FakeChannel());
      expect(runtime.isLocal, isTrue);
    });
  });
}
