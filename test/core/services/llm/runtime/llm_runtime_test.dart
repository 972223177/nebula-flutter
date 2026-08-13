import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/cloud_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_to_grammar.dart';

/// 记录传入 streamChat 参数并回放伪造流的 Fake InferenceChannel。
class FakeInferenceChannel implements InferenceChannel {
  String? lastGrammar;
  List<LlamaChatMessage>? lastHistory;
  bool cancelled = false;

  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    lastHistory = history;
    lastGrammar = grammar;
    // 每次调用返回独立流控制器，避免 "already listened"。
    final controller = StreamController<String>();
    // 立即回放若干 chunk 后关闭（模拟推理完成）。
    final chunks = ['hello', ' world'];
    for (final c in chunks) {
      if (!controller.isClosed) controller.add(c);
    }
    // 用 Future 微任务关闭，避免同步 close 导致 listen 未建立。
    Future.microtask(() {
      if (!controller.isClosed) controller.close();
    });
    return controller.stream;
  }

  void cancelStream() {
    cancelled = true;
  }
}

/// 仅实现抽象方法、未 override 任何规划 getter 的最小具体子类，用于
/// 验证 [LlmRuntime.isPlanningImplemented] 的默认语义（D4 契约硬化）。
class _StubRuntime extends LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream.empty();

  @override
  void cancel() {}
}

/// 声明 supportsPlanning=true 但**未** override isPlanningImplemented 的子类，
/// 用于验证 C1 护栏：仅声明规划意图不会让 isPlanningImplemented 误成 true。
class _PlanningDeclaredRuntime extends LlmRuntime {
  @override
  bool get supportsPlanning => true;

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream.empty();

  @override
  void cancel() {}
}

/// 记录 [ensureChatLoaded] 调用的 [LocalLlmResourceManager] Fake（决策 2 契约单测）。
class _RecordingResourceManager implements LocalLlmResourceManager {
  /// 最近一次 [ensureChatLoaded] 收到的 model；未调用为 null。
  ModelInfo? ensureChatLoadedArg;
  int ensureChatLoadedCalls = 0;

  @override
  bool get isChatLoaded => false;

  @override
  bool get isEmbeddingLoaded => false;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    ensureChatLoadedArg = model;
    ensureChatLoadedCalls++;
  }

  @override
  Future<void> ensureEmbeddingLoaded(ModelInfo model) async {}

  @override
  void releaseEmbedding() {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('D4 契约 isPlanningImplemented getter 默认行为（Phase 2 Nyquist 补测）', () {
    test('LlmRuntime 默认 isPlanningImplemented=false', () {
      final rt = _StubRuntime();
      expect(rt.supportsPlanning, isFalse);
      expect(rt.isPlanningImplemented, isFalse);
    });

    test('仅声明 supportsPlanning=true 而不 override 时 isPlanningImplemented 仍为 false（C1 护栏）', () {
      final rt = _PlanningDeclaredRuntime();
      expect(rt.supportsPlanning, isTrue);
      // 关键硬化契约：声明意图不等于能力已落地，回落 IntentMapStrategy 而非规划路径。
      expect(rt.isPlanningImplemented, isFalse);
    });

    test('LlamadartRuntime.isPlanningImplemented=false', () {
      final rt = LlamadartRuntime(FakeInferenceChannel());
      expect(rt.supportsPlanning, isFalse);
      expect(rt.isPlanningImplemented, isFalse);
    });

    test('占位云端运行时意图声明 supportsPlanning=true 但 isPlanningImplemented=false', () {
      final rt = createPlaceholderCloudRuntime();
      expect(rt.supportsPlanning, isTrue);
      // 占位态：能力事实为未实现，路由据此回落 IntentMapStrategy。
      expect(rt.isPlanningImplemented, isFalse);
    });
  });

  test('LlamadartRuntime 实现 LlmRuntime 且 supportsPlanning=false', () {
    final rt = LlamadartRuntime(FakeInferenceChannel());
    expect(rt, isA<LlmRuntime>());
    expect(rt.supportsPlanning, isFalse);
  });

  group('isLocal 契约（LLM-ENDPOINT-COMPAT §2.2）', () {
    test('LlmRuntime 默认 isLocal=false（云端）', () {
      final rt = _StubRuntime();
      expect(rt.isLocal, isFalse);
    });

    test('LlamadartRuntime.isLocal=true（本地推理端点）', () {
      final rt = LlamadartRuntime(FakeInferenceChannel());
      expect(rt.isLocal, isTrue);
    });
  });

  group('checkStatus 默认契约（LLM-ENDPOINT-COMPAT §2.2）', () {
    test('未 override 的 runtime checkStatus 默认返回 available', () async {
      final rt = _StubRuntime();
      final status = await rt.checkStatus();
      expect(status.isAvailable, isTrue);
    });

    test('未 override 的 runtime ensureReady 默认 noop 不抛', () async {
      final rt = _StubRuntime();
      await rt.ensureReady(); // 不应抛
      expect(true, isTrue);
    });
  });

  test('generate 将 outputSchema→GBNF 注入 streamChat 的 grammar', () async {
    final fake = FakeInferenceChannel();
    final rt = LlamadartRuntime(fake);
    const schema = SchemaEnum(['a', 'b']);
    final expectedGrammar = SchemaToGrammar.toGBNF(schema);

    final stream = rt.generate(
      messages: const [ChatMessage(role: 'user', content: 'hi')],
      outputSchema: schema,
    );
    final collected = await stream.toList();

    expect(collected, ['hello', ' world']);
    // grammar 应透传为预生成的 GBNF 串。
    expect(fake.lastGrammar, expectedGrammar);
    // 本地 ChatMessage 应映射为 llamadart LlamaChatMessage（user 角色）。
    expect(fake.lastHistory, isNotNull);
    expect(fake.lastHistory!.length, 1);
  });

  test('outputSchema 为空时 grammar 为 null（非约束流）', () async {
    final fake = FakeInferenceChannel();
    final rt = LlamadartRuntime(fake);
    await rt
        .generate(
          messages: const [ChatMessage(role: 'system', content: 's')],
          outputSchema: null,
        )
        .toList();
    expect(fake.lastGrammar, isNull);
  });

  test('cancel 可在不抛异常下停止生成流', () async {
    final fake = FakeInferenceChannel();
    final rt = LlamadartRuntime(fake);
    final sub = rt
        .generate(
          messages: const [ChatMessage(role: 'user', content: 'x')],
        )
        .listen((_) {});
    // 外部取消：应清理底层订阅，不抛异常（孤立流不会在超时后抛未捕获异常）。
    rt.cancel();
    await sub.cancel();
    // 再次生成仍可用（cancel 不影响后续实例）。
    final stream2 = rt.generate(
      messages: const [ChatMessage(role: 'user', content: 'y')],
    );
    expect(await stream2.toList(), ['hello', ' world']);
    expect(fake.cancelled, isFalse); // cancel 走底层订阅而非标记 fake 字段
  });

  group('决策 2 ensureReady(chatModel) 契约（LLM-RUNTIME-ensureReady）', () {
    const model = ModelInfo(
      id: 'm1',
      name: 'test-model',
      sizeBytes: 1,
      quant: 'q4',
      url: 'https://example/model',
    );

    test('LlamadartRuntime 注入 resourceManager 时 ensureReady 委托 ensureChatLoaded', () async {
      final res = _RecordingResourceManager();
      final rt = LlamadartRuntime(FakeInferenceChannel(), resourceManager: res);
      await rt.ensureReady(chatModel: model);
      // 本地端点：委托 LocalLlmResourceManager.ensureChatLoaded（幂等加载）。
      expect(res.ensureChatLoadedArg, model);
      expect(res.ensureChatLoadedCalls, 1);
    });

    test('LlamadartRuntime 未注入 resourceManager 时 ensureReady noop 不抛', () async {
      final rt = LlamadartRuntime(FakeInferenceChannel());
      // 测试 Fake 通道无 resourceManager，退化为 noop（与 releaseResources 一致），
      // 避免 Fake 环境误抛 StateError。
      await rt.ensureReady(chatModel: model);
      expect(true, isTrue);
    });

    test('LlamadartRuntime 本地端点 chatModel 为 null 时 ensureReady 抛 StateError', () async {
      final res = _RecordingResourceManager();
      final rt = LlamadartRuntime(FakeInferenceChannel(), resourceManager: res);
      await expectLater(
        rt.ensureReady(chatModel: null),
        throwsStateError,
      );
      expect(res.ensureChatLoadedCalls, 0);
    });

    test('云端 runtime ensureReady 忽略 chatModel 参数 noop（不加载本地模型）', () async {
      final rt = createPlaceholderCloudRuntime();
      await rt.ensureReady(chatModel: model); // 云端：忽略入参，不抛
      expect(true, isTrue);
    });

    test('未覆写 ensureReady 的 runtime 默认 noop（chatModel 参数可选）', () async {
      final rt = _StubRuntime();
      await rt.ensureReady(chatModel: model); // 默认实现忽略入参
      expect(true, isTrue);
    });
  });
}
