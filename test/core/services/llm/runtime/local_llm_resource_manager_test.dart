import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';

/// 记录 load/unload 调用序与当前槽位的 Fake 控制器。
class FakeLlmModelController implements LlmModelController {
  final List<String> calls = [];
  ModelSlot? currentSlot;
  bool ready = true;

  @override
  Future<void> load(
    ModelInfo model, {
    required ModelSlot slot,
    int contextSize = 2048,
  }) async {
    calls.add('load:${slot.name}:${model.id}');
    currentSlot = slot;
  }

  @override
  void unload() {
    calls.add('unload:${currentSlot?.name}');
    currentSlot = null;
  }

  @override
  void unloadSlot(ModelSlot slot) {
    calls.add('unload:${slot.name}');
    currentSlot = null;
  }

  @override
  bool get isReady => ready;
}

final chatModel = const ModelInfo(
  id: 'minicpm5',
  name: 'Qwen2.5-0.5B',
  sizeBytes: 491 * 1024 * 1024,
  quant: 'Q4_K_M',
  url: 'https://example.com/a.gguf',
);
final embedModel = const ModelInfo(
  id: 'minilm_embed',
  name: 'all-MiniLM',
  sizeBytes: 24 * 1024 * 1024,
  quant: 'Q8_0',
  url: 'https://example.com/b.gguf',
  isEmbedding: true,
);

void main() {
  test('chat↔embedding 互斥：ensureEmbeddingLoaded 先 unload chat', () async {
    final ctrl = FakeLlmModelController();
    final mgr = LocalLlmResourceManager(ctrl);
    await mgr.ensureChatLoaded(chatModel);
    await mgr.ensureEmbeddingLoaded(embedModel);
    // 调用序：load chat → unload chat → load embedding。
    expect(ctrl.calls, [
      'load:chat:minicpm5',
      'unload:chat',
      'load:embedding:minilm_embed',
    ]);
    expect(ctrl.currentSlot, ModelSlot.embedding);
  });

  test('重复 ensureChatLoaded 不重复 load', () async {
    final ctrl = FakeLlmModelController();
    final mgr = LocalLlmResourceManager(ctrl);
    await mgr.ensureChatLoaded(chatModel);
    await mgr.ensureChatLoaded(chatModel);
    // 仅一次 load（第二次幂等命中，仅 _touch）。
    final loads = ctrl.calls.where((c) => c.startsWith('load:chat')).toList();
    expect(loads.length, 1);
  });

  test('注入极小 idleTimeout 触发 _unloadCurrent', () async {
    final ctrl = FakeLlmModelController();
    final mgr = LocalLlmResourceManager(
      ctrl,
      idleTimeout: const Duration(milliseconds: 10),
    );
    await mgr.ensureChatLoaded(chatModel);
    expect(ctrl.currentSlot, ModelSlot.chat);
    // 等待超过 idleTimeout。
    await Future.delayed(const Duration(milliseconds: 50));
    expect(ctrl.calls, contains('unload:chat'));
    expect(ctrl.currentSlot, isNull);
  });

  test('releaseEmbedding 仅释放 embedding 槽位', () async {
    final ctrl = FakeLlmModelController();
    final mgr = LocalLlmResourceManager(ctrl);
    // 当前为 chat 时调用 releaseEmbedding 不应卸载。
    await mgr.ensureChatLoaded(chatModel);
    mgr.releaseEmbedding();
    expect(ctrl.currentSlot, ModelSlot.chat,
        reason: 'chat 槽不应被 releaseEmbedding 卸载');
    expect(ctrl.calls.where((c) => c.startsWith('unload')), isEmpty);
    // 切换到 embedding 后再 release 才卸载。
    await mgr.ensureEmbeddingLoaded(embedModel);
    mgr.releaseEmbedding();
    expect(ctrl.currentSlot, isNull);
    expect(ctrl.calls, contains('unload:embedding'));
  });

  test('F-01 回归：复用 ensureChatLoaded 后闲置超时仍触发卸载', () async {
    final ctrl = FakeLlmModelController();
    final mgr = LocalLlmResourceManager(
      ctrl,
      idleTimeout: const Duration(milliseconds: 10),
    );
    await mgr.ensureChatLoaded(chatModel); // 首次 load + 排定 timer
    await mgr.ensureChatLoaded(chatModel); // 幂等 _touch（应重排 timer）
    await Future.delayed(const Duration(milliseconds: 50));
    // 修复前：幂等分支未重排 timer，首次 idle 窗口后模型永不再自动卸载。
    expect(ctrl.calls, contains('unload:chat'));
    expect(ctrl.currentSlot, isNull);
  });

  group('G3 就绪态 getter（isChatLoaded / isEmbeddingLoaded）（Phase 1a Nyquist 补测）', () {
    test('ensureChatLoaded 后 isChatLoaded=true 且 isEmbeddingLoaded=false', () async {
      final mgr = LocalLlmResourceManager(FakeLlmModelController());
      await mgr.ensureChatLoaded(chatModel);
      expect(mgr.isChatLoaded, isTrue);
      expect(mgr.isEmbeddingLoaded, isFalse);
    });

    test('ensureEmbeddingLoaded 后 isEmbeddingLoaded=true 且 isChatLoaded=false',
        () async {
      final mgr = LocalLlmResourceManager(FakeLlmModelController());
      await mgr.ensureEmbeddingLoaded(embedModel);
      expect(mgr.isEmbeddingLoaded, isTrue);
      expect(mgr.isChatLoaded, isFalse);
    });

    test('dispose 后两者均 false', () async {
      final mgr = LocalLlmResourceManager(FakeLlmModelController());
      await mgr.ensureChatLoaded(chatModel);
      await mgr.dispose();
      expect(mgr.isChatLoaded, isFalse);
      expect(mgr.isEmbeddingLoaded, isFalse);
    });
  });
}
