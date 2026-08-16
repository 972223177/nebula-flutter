import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/model_info.dart';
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

/// 可配置 isChatLoaded + 记录 ensureChatLoaded 调用的 Fake manager
/// （验证 ensureReady 的 chatModel 就绪语义）。
final class _FakeChatResourceManager implements LocalLlmResourceManager {
  _FakeChatResourceManager({required this.chatLoaded});

  final bool chatLoaded;
  ModelInfo? lastEnsureChatModel;

  @override
  bool get isChatLoaded => chatLoaded;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    lastEnsureChatModel = model;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 不触发任何真实引擎的 Fake 通道。
final class _FakeChannel implements InferenceChannel {
  const _FakeChannel();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _testModel = ModelInfo(
  id: 'm1',
  name: 'm1',
  sizeBytes: 1024,
  quant: 'Q4_K_M',
  url: '',
  isEmbedding: false,
);

void main() {
  group('LlamadartRuntime.releaseResources（本地释放委托）', () {
    test('注入 resourceManager 时 releaseResources 应委托其 dispose', () async {
      final spy = _SpyLocalLlmResourceManager();
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: spy);
      await runtime.releaseResources();
      expect(spy.disposed, isTrue);
    });

    test('未注入 resourceManager 时 releaseResources 退化为 noop（不抛错）', () async {
      final runtime = LlamadartRuntime(const _FakeChannel());
      expect(() => runtime.releaseResources(), returnsNormally);
    });

    test('isLocal 为 true（本地端点元数据契约）', () {
      final runtime = LlamadartRuntime(const _FakeChannel());
      expect(runtime.isLocal, isTrue);
    });
  });

  group('LlamadartRuntime.ensureReady（chatModel 就绪语义）', () {
    test('chat 槽已就绪且未携带 chatModel 时应幂等短路（不抛、不重装载）', () async {
      // 修复「local 模式发消息不推理」B 兜底：调用方未携带 chatModel 但
      // chat 槽引擎已就绪 -> 信任现状短路；修复前此处必抛 StateError。
      final manager = _FakeChatResourceManager(chatLoaded: true);
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: manager);
      await runtime.ensureReady(); // chatModel: null
      expect(manager.lastEnsureChatModel, isNull); // 未触发重装载
    });

    test('chat 槽未就绪且未携带 chatModel 时仍抛 StateError（语义保持）', () async {
      final manager = _FakeChatResourceManager(chatLoaded: false);
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: manager);
      expect(
        () => runtime.ensureReady(),
        throwsA(isA<StateError>()),
      );
    });

    test('携带 chatModel 时应委托 ensureChatLoaded（即使 chat 槽已就绪，允许换模型）', () async {
      final manager = _FakeChatResourceManager(chatLoaded: true);
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: manager);
      await runtime.ensureReady(chatModel: _testModel);
      expect(manager.lastEnsureChatModel, same(_testModel));
    });
  });
}
