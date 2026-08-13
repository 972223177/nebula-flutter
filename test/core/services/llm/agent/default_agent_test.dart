/// DefaultAgent 资源/工具/模型接线测试（T-A1 / AGENT-01 验收）。
///
/// 反证 DefaultAgent 真正把注入的 resources/tools/chatModel 透传给 SkillContext：
/// ReplySkill 依赖 ctx.chatModel + ctx.resources.ensureChatLoaded，SearchHistorySkill
/// 不应调用 LLM（用会抛错的 runtime 反证）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/planner.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';

/// 捕获式 LlmRuntime：产出合法 Reply JSON。
///
/// 默认 [isLocal]=true（本地推理语义，测试断言 ensureChatLoaded 被触发）；
/// Phase A 统一就绪后，云端用例显式传 false（noop）。
class _CaptureLlmRuntime extends LlmRuntime {
  final bool local;

  /// 本地语义时 [ensureReady] 委托的资源管理器（模拟真实 LlamadartRuntime 契约，
  /// 决策 3 后 Skill 内 ensureReady 统一经 runtime 薄委托）。
  final LocalLlmResourceManager? resourceManager;
  _CaptureLlmRuntime({this.local = true, this.resourceManager});

  @override
  bool get isLocal => local;

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    if (!local) return; // 云端 noop
    if (chatModel == null) throw StateError('未配置聊天模型');
    await resourceManager?.ensureChatLoaded(chatModel);
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    yield '{"reply":"好的","tone":"casual"}';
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

/// 会抛错的 LlmRuntime：SearchHistorySkill 不应触发。
class _ThrowingLlmRuntime extends LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    throw StateError('不应调用 LLM');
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

/// 不抛的 ResourceManager：记录 ensureChatLoaded 入参。
class _NoopResourceManager implements LocalLlmResourceManager {
  ModelInfo? ensureChatLoadedArg;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    ensureChatLoadedArg = model;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMessagesDao implements MessagesDao {
  final List<MessageModel> recent;
  final List<MessageSearchResult> search;

  _FakeMessagesDao({this.recent = const [], this.search = const []});

  @override
  Future<List<MessageModel>> listRecentByConversation(
    String conversationId, {
    int limit = 20,
  }) async => recent;

  @override
  Future<List<MessageSearchResult>> searchByContent(
    String query, {
    String? conversationId,
    int limit = 50,
  }) async => search;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _model = const ModelInfo(
  id: 'm1',
  name: 'test-model',
  sizeBytes: 1,
  quant: 'q4',
  url: 'https://example/model',
);

Future<List<AgentEvent>> _run(Agent agent, AgentInput input) async {
  final events = <AgentEvent>[];
  await for (final e in agent.run(input)) {
    events.add(e);
  }
  return events;
}

void main() {
  group('DefaultAgent 接线（T-A1）', () {
    test('注入 chatModel+resources 后 ReplySkill 应成功并复用模型', () async {
      final registry = InMemorySkillRegistry();
      registry.register(
        ReplySkill(
          messages: _FakeMessagesDao(
            recent: [
              const MessageModel(
                localId: '1',
                conversationId: 'c1',
                senderUid: 1,
                content: '在吗',
                clientTs: 1,
              ),
            ],
          ),
        ),
      );
      final res = _NoopResourceManager();
      final agent = DefaultAgent(
        registry: registry,
        // 决策 3：Fake runtime 注入 resourceManager，使 ctx.ensureReady → runtime
        // ensureReady 委托 ensureChatLoaded（模拟真实 LlamadartRuntime 契约）。
        runtime: _CaptureLlmRuntime(resourceManager: res),
        strategy: IntentMapStrategy(),
        approval: ApprovalManager(trustAll: true),
        resources: res,
        chatModel: _model,
      );

      final events = await _run(
        agent,
        const AgentInput(intent: 'reply', params: {'conversationId': 'c1'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'ReplySkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['reply'], isNotEmpty);
      // 证明 resources 真实注入且 ensureChatLoaded 收到同一模型。
      expect(res.ensureChatLoadedArg, _model);
    });

    test('未注入 chatModel 时 ReplySkill 应 SkillFailure(NO_CHAT_MODEL)', () async {
      final registry = InMemorySkillRegistry();
      registry.register(ReplySkill(messages: _FakeMessagesDao()));
      final agent = DefaultAgent(
        registry: registry,
        // 决策 3：本地语义（isLocal=true）runtime ensureReady 遇 chatModel null 抛
        // StateError → Skill 兜底转 SkillFailure（原手写 isLocal 分支已收敛）。
        runtime: _CaptureLlmRuntime(),
        strategy: IntentMapStrategy(),
        approval: ApprovalManager(trustAll: true),
        // 故意不传 chatModel（模拟旧代码缺口）。
      );

      final events = await _run(
        agent,
        const AgentInput(intent: 'reply', params: {'conversationId': 'c1'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.result, isA<SkillFailure>());
      expect(resultEvent.result.error, contains('聊天模型'));
    });

    test('云端推理 ensureReady noop：chatModel null 不失败（Phase A 统一就绪）', () async {
      final registry = InMemorySkillRegistry();
      registry.register(ReplySkill(messages: _FakeMessagesDao()));
      final res = _NoopResourceManager();
      final agent = DefaultAgent(
        registry: registry,
        runtime: _CaptureLlmRuntime(local: false), // 云端（isLocal=false）
        strategy: IntentMapStrategy(),
        approval: ApprovalManager(trustAll: true),
        resources: res,
        // 不传 chatModel：云端 ensureReady noop，不应因未配置模型失败。
      );

      final events = await _run(
        agent,
        const AgentInput(intent: 'reply', params: {'conversationId': 'c1'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.result, isA<SkillSuccess>(),
          reason: '云端推理不校验本地 chatModel，ensureReady noop');
      // 云端 ensureReady 不触发本地加载。
      expect(res.ensureChatLoadedArg, isNull,
          reason: '云端 ensureReady noop，不应调 ensureChatLoaded');
    });

    test('SearchHistorySkill 经 DefaultAgent 执行 不触发 LLM（误调即抛）', () async {
      final registry = InMemorySkillRegistry();
      registry.register(
        SearchHistorySkill(
          messages: _FakeMessagesDao(
            search: [
              const MessageSearchResult(
                localId: 'l1',
                conversationId: 'c1',
                senderUid: 7,
                sortKey: 1,
                content: 'hello',
                snippet: '<b>hello</b>',
              ),
            ],
          ),
        ),
      );
      final agent = DefaultAgent(
        registry: registry,
        runtime: _ThrowingLlmRuntime(),
        strategy: IntentMapStrategy(),
        approval: ApprovalManager(trustAll: true),
        resources: _NoopResourceManager(),
      );

      final events = await _run(
        agent,
        const AgentInput(intent: 'search_history', params: {'query': 'hello'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'SearchHistorySkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['count'], 1);
    });
  });
}
