/// GAP 2 / OBS-02 · A2 行为验证：每个 Skill 的 [execute] 必须经 [SkillTracer]
/// 包裹运行，向注入的真实 [InMemoryTracer] 发射恰好一条 [SkillTraceEvent]
/// （含正确 skillName / elapsedMs / 可选 error）。
///
/// 现有 skill 单测使用 [AgentTracer.noop()] 且从不断言 trace 发射，本文件补
/// 真实 tracer 注入的行为验证，覆盖 reply / polish / search_history 三个 Skill。
// ignore_for_file: prefer_const_constructors
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/in_memory_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';

/// 捕获式 LlmRuntime：记录入参 messages 并产出预设 JSON。
class _CaptureLlmRuntime implements LlmRuntime {
  List<ChatMessage>? captured;
  final List<String> chunks;

  _CaptureLlmRuntime(this.chunks);

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    captured = messages;
    final c = StreamController<String>();
    for (final ch in chunks) {
      c.add(ch);
    }
    c.close();
    return c.stream;
  }

  @override
  void cancel() {}

  @override
  bool get supportsPlanning => false;

  @override
  bool get isPlanningImplemented => false;
  @override
  bool get supportsStructuredOutput => true;
}

/// ResourceManager noop：ensureChatLoaded 不抛。
class _NoopResourceManager implements LocalLlmResourceManager {
  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMessagesDao implements MessagesDao {
  final List<MessageModel> recent;

  _FakeMessagesDao({this.recent = const []});

  @override
  Future<List<MessageModel>> listRecentByConversation(
    String conversationId, {
    int limit = 20,
  }) async => recent.take(limit).toList(growable: false);

  @override
  Future<List<MessageSearchResult>> searchByContent(
    String query, {
    String? conversationId,
    int limit = 50,
  }) async => const <MessageSearchResult>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _model = ModelInfo(
  id: 'm1',
  name: 'test-model',
  sizeBytes: 1,
  quant: 'q4',
  url: 'https://example/model',
);

/// 用真实 [InMemoryTracer] 构造 [SkillContext]，供 tracer 集成断言。
SkillContext _ctx({
  required LlmRuntime llm,
  required LocalLlmResourceManager resources,
  required AgentTracer tracer,
  ModelInfo? chatModel,
}) => SkillContext(
  llm: llm,
  tools: const ToolRuntime.noop(),
  resources: resources,
  skills: InMemorySkillRegistry(),
  tracer: tracer,
  cancel: const CancellationToken.noop(),
  chatModel: chatModel,
);

void main() {
  group('OBS-02 Skill execute 应 经 SkillTracer 发射 SkillTraceEvent', () {
    test('ReplySkill 成功 应 发射 1 条 SkillTraceEvent 且 skillName=ReplySkill',
        () async {
      final tracer = inMemoryTracer();
      final events = <TraceEvent>[];
      final sub = tracer.stream.listen(events.add);

      final dao = _FakeMessagesDao(
        recent: [
          const MessageModel(
            localId: '1',
            conversationId: 'c1',
            senderUid: 1,
            content: '你好',
            clientTs: 1,
          ),
        ],
      );
      final skill = ReplySkill(messages: dao);
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1', 'tone': 'casual'}),
        _ctx(
          llm: _CaptureLlmRuntime(['{"reply":"我来帮你","tone":"casual"}']),
          resources: _NoopResourceManager(),
          tracer: tracer,
          chatModel: _model,
        ),
      );

      expect(result, isA<SkillSuccess>());
      // 等待广播流异步回放（Skill 的 _run 为 async，span 完成在其后 microtask）。
      await Future<void>.delayed(Duration.zero);
      // 恰发射 1 条事件。
      expect(events, hasLength(1));
      final ev = events.single;
      expect(ev, isA<SkillTraceEvent>());
      final skillEv = ev as SkillTraceEvent;
      expect(skillEv.skillName, 'ReplySkill');
      expect(skillEv.version, skill.version);
      expect(skillEv.error, isNull);
      // 成功路径带 output 摘要。
      expect(skillEv.output, isNotNull);
      expect(skillEv.elapsedMs, greaterThanOrEqualTo(0));

      await sub.cancel();
    });

    test('ReplySkill 业务失败 应 发射带 error 的 SkillTraceEvent（不崩溃）',
        () async {
      final tracer = inMemoryTracer();
      final events = <TraceEvent>[];
      final sub = tracer.stream.listen(events.add);

      // 缺 conversationId → 业务 SkillFailure，应标记 error。
      final skill = ReplySkill(messages: _FakeMessagesDao());
      final result = await skill.execute(
        const SkillInput({}),
        _ctx(
          llm: _CaptureLlmRuntime(['{}']),
          resources: _NoopResourceManager(),
          tracer: tracer,
          chatModel: _model,
        ),
      );

      expect(result, isA<SkillFailure>());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      final skillEv = events.single as SkillTraceEvent;
      expect(skillEv.skillName, 'ReplySkill');
      expect(skillEv.error, isNotNull);
      expect(skillEv.error, contains('conversationId'));
      expect(skillEv.output, isNull);

      await sub.cancel();
    });

    test('PolishSkill 成功 应 发射 1 条 SkillTraceEvent 且 skillName=polish',
        () async {
      final tracer = inMemoryTracer();
      final events = <TraceEvent>[];
      final sub = tracer.stream.listen(events.add);

      final skill = PolishSkill(outputFilter: OutputFilter());
      final result = await skill.execute(
        SkillInput({'text': '周末去爬山不'}),
        _ctx(
          llm: _CaptureLlmRuntime(['{"action":"polish","text":"周末一起去爬山怎么样"}']),
          resources: _NoopResourceManager(),
          tracer: tracer,
          chatModel: _model,
        ),
      );

      expect(result, isA<SkillSuccess>());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      final skillEv = events.single as SkillTraceEvent;
      expect(skillEv.skillName, 'polish');
      expect(skillEv.version, skill.version);
      expect(skillEv.error, isNull);
      expect(skillEv.output, isNotNull);

      await sub.cancel();
    });

    test('SearchHistorySkill 成功 应 发射 1 条 SkillTraceEvent 且 skillName=SearchHistorySkill',
        () async {
      final tracer = inMemoryTracer();
      final events = <TraceEvent>[];
      final sub = tracer.stream.listen(events.add);

      final skill = SearchHistorySkill(messages: _FakeMessagesDao());
      final result = await skill.execute(
        const SkillInput({'query': 'hello'}),
        _ctx(
          llm: _CaptureLlmRuntime([]),
          resources: _NoopResourceManager(),
          tracer: tracer,
          chatModel: _model,
        ),
      );

      expect(result, isA<SkillSuccess>());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      final skillEv = events.single as SkillTraceEvent;
      expect(skillEv.skillName, 'SearchHistorySkill');
      expect(skillEv.error, isNull);
      expect(skillEv.output, isNotNull);

      await sub.cancel();
    });
  });
}
