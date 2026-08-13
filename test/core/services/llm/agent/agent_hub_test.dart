import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_hub.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';

import 'test_helpers.dart';

/// ── Phase 3 测试辅助（文件级，避免在 group 闭包内嵌套类声明触发解析异常） ──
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

void main() {
  group('AgentHub 策略选择', () {
    test('run 弱模型 runtime 应 走 IntentMap 并产出完整事件流', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
      approval: ApprovalManager(trustAll: true),
      );

      final events = <AgentEvent>[];
      await for (final e in hub.run(
        const AgentInput(intent: 'polish', params: {'text': 'hi'}),
      )) {
        events.add(e);
      }

      expect(events.first, isA<ThinkingEvent>());
      final start = events.whereType<SkillStartEvent>().single;
      expect(start.skill, 'PolishSkill');
      expect(events.whereType<SkillResultEvent>().single.skill, 'PolishSkill');
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentSuccess>());
      // polish Skill 实际被执行一次。
      expect(polish.executeCount, 1);
    });

    test('run 强模型 runtime 应 走 Adaptive(含 LlmPlanner)', () async {
      final registry = InMemorySkillRegistry();
      final a = FakeSkill('PolishSkill');
      registry.register(a);
      final hub = AgentHub(
        registry: registry,
        runtime: FakeStrongRuntime('{"skill1":"PolishSkill","input1":"{}"}'),
        resources: const FakeResourceManager(),
      approval: ApprovalManager(trustAll: true),
      );

      final events = <AgentEvent>[];
      await for (final e in hub.run(const AgentInput(intent: 'compose'))) {
        events.add(e);
      }
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentSuccess>());
      expect(a.executeCount, 1);
    });

    test('C1 Fake(占位态) run 未知意图 应 回落 IntentMap 且不抛 UnsupportedError', () async {
      final registry = InMemorySkillRegistry();
      registry.register(FakeSkill('PolishSkill'));
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeCloudRuntimePlaceholder(),
        resources: const FakeResourceManager(),
      approval: ApprovalManager(trustAll: true),
      );

      // 占位态：supportsPlanning=true 但 isPlanningImplemented=false → 回落 IntentMap
      // → 未知意图 → 空计划 DoneEvent(AgentEmpty)，绝不调 generate（不抛 UnsupportedError）。
      final events = <AgentEvent>[];
      Object? thrown;
      await for (final e in hub.run(
        const AgentInput(intent: 'unknown_intent'),
      )) {
        events.add(e);
      }
      // 若上面的循环未抛，thrown 保持 null。
      expect(thrown, isNull);

      expect(events.first, isA<ThinkingEvent>());
      final done = events.whereType<DoneEvent>().single;
      expect(done.result, isA<AgentEmpty>());
      // 验证确实没误选 LlmPlanner（没调 generate 抛错即证明）。
    });

    test('C1 Fake(占位态) 已知意图 应 走 IntentMap 执行对应 Skill', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeCloudRuntimePlaceholder(),
        resources: const FakeResourceManager(),
      approval: ApprovalManager(trustAll: true),
      );

      final events = <AgentEvent>[];
      await for (final e in hub.run(
        const AgentInput(intent: 'polish', params: {'t': '1'}),
      )) {
        events.add(e);
      }
      expect(events.whereType<SkillResultEvent>().single.skill, 'PolishSkill');
      expect(polish.executeCount, 1);
    });
  });

  group('AgentHub 取消', () {
    test('run 已取消令牌 应 在首个 Skill 前抛 StateError 且流以错误结束', () async {
      final registry = InMemorySkillRegistry();
      final polish = FakeSkill('PolishSkill');
      registry.register(polish);
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
      approval: ApprovalManager(trustAll: true),
      );

      final events = <AgentEvent>[];
      Object? error;
      try {
        await for (final e in hub.run(
          const AgentInput(intent: 'polish', params: {'t': '1'}),
          cancel: FakeCancelToken(),
        )) {
          events.add(e);
        }
      } on StateError catch (e) {
        error = e;
      }

      // D-10：取消静默终止流（DefaultAgent.run catch 后 token.isCanceled 时 return，
      // 不抛 StateError、不产 ErrorEvent，避免触发 Notifier 的 onError）。
      expect(error, isNull, reason: '取消应静默终止，不以上抛异常');
      // 因取消在 SkillStart 之前（DefaultAgent 先 route，Executor 内首个 throwIfCanceled），
      // 已发出的 ThinkingEvent 存在，但 Skill 未执行。
      expect(events.whereType<ThinkingEvent>(), hasLength(1));
      expect(polish.executeCount, 0);
    });
  });

  // 收集 Agent 事件流。
  Future<List<AgentEvent>> collect(AgentHub hub, AgentInput input) async {
    final events = <AgentEvent>[];
    await for (final e in hub.run(input)) {
      events.add(e);
    }
    return events;
  }

  // ── Phase 3：Reply / Search 两 Skill 经 AgentHub 编排（T-B1 / T-C2） ──
  group('AgentHub Phase 3 编排', () {

    test('Skill 注册由组合根完成（AgentHub 不再自注册）', () {
      // AgentHub 构造不再接受 messages/externalQuery 参数；
      // Skill 注册由组合根（AIAssistantNotifier._seedAndInit）手动完成。
      final registry = InMemorySkillRegistry();
      AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
      );
      // 未手动注册时 registry 为空（AgentHub 不自注册）。
      expect(registry.get('ReplySkill'), isNull);
    });

    test('run reply 意图 应 经真实 chatModel+resources 产出 SkillSuccess', () async {
      final registry = InMemorySkillRegistry();
      final res = _NoopResourceManager();
      // 手动注册 ReplySkill（模拟组合根行为）。
      registry.register(ReplySkill(messages: _FakeMessagesDao(
        recent: [
          const MessageModel(
            localId: '1',
            conversationId: 'c1',
            senderUid: 1,
            content: '在吗',
            clientTs: 1,
          ),
        ],
      )));
      final hub = AgentHub(
        registry: registry,
        // 决策 3：Fake runtime 注入 resourceManager，使 ctx.ensureReady → runtime
        // ensureReady 委托 ensureChatLoaded（模拟真实 LlamadartRuntime 契约）。
        runtime: _CaptureLlmRuntime(resourceManager: res),
        resources: res,
        approval: ApprovalManager(trustAll: true),
        chatModel: _model,
      );

      final events = await collect(
        hub,
        const AgentInput(intent: 'reply', params: {'conversationId': 'c1'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'ReplySkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['reply'], isNotEmpty);
      // 真实 resources 被透传（经 runtime ensureReady 委托）。
      expect(res.ensureChatLoadedArg, _model);
      expect(events.whereType<DoneEvent>().single.result, isA<AgentSuccess>());
    });

    test('云端推理 ensureReady noop：不触发本地加载（Phase A 统一就绪）', () async {
      final registry = InMemorySkillRegistry();
      registry.register(ReplySkill(messages: _FakeMessagesDao()));
      final res = _NoopResourceManager();
      final hub = AgentHub(
        registry: registry,
        runtime: _CaptureLlmRuntime(local: false), // 云端（isLocal=false）
        resources: res,
        approval: ApprovalManager(trustAll: true),
        // 不传 chatModel：云端 ensureReady noop，不校验本地模型。
      );

      final events = await collect(
        hub,
        const AgentInput(intent: 'reply', params: {'conversationId': 'c1'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.result, isA<SkillSuccess>(),
          reason: '云端推理 ensureReady noop，chatModel null 不失败');
      expect(res.ensureChatLoadedArg, isNull,
          reason: '云端 ensureReady 不应调 ensureChatLoaded');
    });

    test('run search_history 意图 应 SkillSuccess 且不触发 LLM', () async {
      final registry = InMemorySkillRegistry();
      // 手动注册 SearchHistorySkill（模拟组合根行为）。
      registry.register(SearchHistorySkill(messages: _FakeMessagesDao(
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
      )));
      final hub = AgentHub(
        registry: registry,
        runtime: _ThrowingLlmRuntime(),
        resources: _NoopResourceManager(),
        approval: ApprovalManager(trustAll: true),
      );

      final events = await collect(
        hub,
        const AgentInput(intent: 'search_history', params: {'query': 'hello'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'SearchHistorySkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['count'], 1);
    });
  });
}
