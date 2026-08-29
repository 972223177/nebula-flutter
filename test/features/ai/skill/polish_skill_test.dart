// ignore_for_file: prefer_const_constructors
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';

/// 捕获传入 [generate] 的 messages，便于断言风格指令注入；并按 [chunks] 回放 JSON。
class _CaptureLlmRuntime extends LlmRuntime {
  List<ChatMessage>? lastMessages;
  final List<String> chunks;

  /// 推理来源（决策 3）：默认云端（isLocal=false）。本地语义测试（chatModel
  /// 校验）传 true。
  final bool local;
  _CaptureLlmRuntime(this.chunks, {this.local = false});

  @override
  bool get isLocal => local;

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 决策 3：Skill 内 ensureReady 统一走 runtime 薄委托。本地语义模拟真实
    // LlamadartRuntime 契约——chatModel null 抛 StateError（云端 noop）。
    if (!local) return;
    if (chatModel == null) throw StateError('未配置 chat 模型');
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    lastMessages = messages;
    final c = StreamController<String>();
    for (final ch in chunks) {
      c.add(ch);
    }
    c.close();
    return c.stream;
  }

  @override
  void cancel() {}
}

class _FakeChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
}

class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 仅作构造占位（PolishSkill 测试不真正加载模型，[ensureChatLoaded] 被 fake 覆盖）。
class _FakeModelManager extends ModelManager {
  _FakeModelManager()
      : super(
          _FakeChannel(),
          _FakeChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  @override
  bool get isReady => true;
}

class _FakeResourceManager extends LocalLlmResourceManager {
  _FakeResourceManager() : super(_FakeModelManager());

  @override
  bool get isChatLoaded => true;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {}
}

class _FakeSkillRegistry extends SkillRegistry {
  @override
  Skill? get(String name) => null;
  @override
  void register(Skill skill) {}
  @override
  void unregister(String name) {}
  @override
  List<Skill> list() => const [];
  @override
  Future<T> call<T>(String name, Map<String, dynamic> input) =>
      throw UnimplementedError();
  @override
  List<Map<String, dynamic>> describeAll() => const [];
}

const _chatModel = ModelInfo(
  id: 'test-chat',
  name: 'Test Chat',
  sizeBytes: 1000,
  quant: 'q4',
  url: 'http://x',
);

SkillContext _ctx(_CaptureLlmRuntime runtime) => SkillContext(
      llm: runtime,
      tools: const ToolRuntime.noop(),
      resources: _FakeResourceManager(),
      skills: _FakeSkillRegistry(),
      tracer: const AgentTracer.noop(),
      cancel: const CancellationToken.noop(),
      chatModel: _chatModel,
    );

void main() {
  test('PolishSkill 执行 应 产出单条润色候选（action=polish）', () async {
    final runtime = _CaptureLlmRuntime(
      ['{"action":"polish","text":"周末一起去爬山怎么样"}'],
    );
    final skill = PolishSkill(outputFilter: OutputFilter());
    final result = await skill.execute(
      SkillInput({'text': '周末去爬山不'}),
      _ctx(runtime),
    );
    expect(result, isA<SkillSuccess>());
    final value = result.value;
    expect(value['action'], 'polish');
    expect(value['text'], '周末一起去爬山怎么样');
  });

  test('PolishSkill formal 风格 应 在 prompt 注入「正式」指令', () async {
    final runtime = _CaptureLlmRuntime(
      ['{"action":"polish","text":"您好，请问有什么可以帮您。"}'],
    );
    final skill = PolishSkill(outputFilter: OutputFilter());
    await skill.execute(
      SkillInput({'text': '你好', 'style': 'formal'}),
      _ctx(runtime),
    );
    expect(runtime.lastMessages, isNotNull);
    final full = runtime.lastMessages!.map((m) => m.content).join('\n');
    expect(full, contains('正式'));
  });

  test('PolishSkill skip 动作 应 返回 action=skip 且空文本', () async {
    final runtime = _CaptureLlmRuntime(
      ['{"action":"skip","reason":"原文已通顺完整"}'],
    );
    final skill = PolishSkill(outputFilter: OutputFilter());
    final result = await skill.execute(
      SkillInput({'text': '已经很通顺了', 'style': 'natural'}),
      _ctx(runtime),
    );
    expect(result, isA<SkillSuccess>());
    final value = result.value;
    expect(value['action'], 'skip');
    expect(value['text'], '');
  });

  test('PolishSkill 本地推理 chatModel 为 null 应 返回 SkillFailure(NO_CHAT_MODEL)', () async {
    // 决策 3：本地语义（isLocal=true）经 ctx.ensureReady → runtime ensureReady
    // 抛 StateError → Skill 兜底转 SkillFailure（原手写 isLocal 分支已收敛）。
    final runtime = _CaptureLlmRuntime(['{}'], local: true);
    final skill = PolishSkill(outputFilter: OutputFilter());
    final result = await skill.execute(
      SkillInput({'text': 'x'}),
      SkillContext(
        llm: runtime,
        tools: const ToolRuntime.noop(),
        resources: _FakeResourceManager(),
        skills: _FakeSkillRegistry(),
        tracer: const AgentTracer.noop(),
        cancel: const CancellationToken.noop(),
        chatModel: null,
      ),
    );
    expect(result, isA<SkillFailure>());
    expect(result.error, contains('chat 模型'));
  });
}
