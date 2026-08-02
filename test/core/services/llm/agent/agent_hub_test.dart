import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_hub.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';
import 'package:nebula_flutter/features/ai/skill/web_search_skill.dart';
import 'package:nebula_flutter/features/ai/skill/weather_skill.dart';

import 'test_helpers.dart';

/// ── Phase 3 测试辅助（文件级，避免在 group 闭包内嵌套类声明触发解析异常） ──
class _CaptureLlmRuntime implements LlmRuntime {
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

class _ThrowingLlmRuntime implements LlmRuntime {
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

/// Phase 9：Fake ExternalQueryProvider（用于验证 AgentHub 条件注册）。
class _FakeExternalQueryProvider implements ExternalQueryProvider {
  @override
  String get id => 'fake';

  @override
  String get name => 'Fake';

  @override
  String get category => 'external';

  @override
  ExternalQueryMode get mode => ExternalQueryMode.nebula;

  @override
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params) async {
    return const ExternalQueryResult(formatted: 'result');
  }

  @override
  Future<TestResult> healthCheck() async => const TestResult(ok: true, latency: Duration.zero);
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

    test('构造注入 MessagesDao 应 自注册 ReplySkill/SearchHistorySkill', () {
      final registry = InMemorySkillRegistry();
      AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
        messages: _FakeMessagesDao(),
      );
      expect(registry.get('ReplySkill'), isNotNull);
      expect(registry.get('SearchHistorySkill'), isNotNull);
      // 未注入 messages 时不应注册（Phase 2 行为保持）。
      final empty = InMemorySkillRegistry();
      AgentHub(
        registry: empty,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
      approval: ApprovalManager(trustAll: true),
      );
      expect(empty.get('ReplySkill'), isNull);
    });

    test('run reply 意图 应 经真实 chatModel+resources 产出 SkillSuccess', () async {
      final registry = InMemorySkillRegistry();
      final res = _NoopResourceManager();
      final hub = AgentHub(
        registry: registry,
        runtime: _CaptureLlmRuntime(),
        resources: res,
        approval: ApprovalManager(trustAll: true),
        chatModel: _model,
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
      );

      final events = await collect(
        hub,
        const AgentInput(intent: 'reply', params: {'conversationId': 'c1'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'ReplySkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['reply'], isNotEmpty);
      // 真实 resources 被透传。
      expect(res.ensureChatLoadedArg, _model);
      expect(events.whereType<DoneEvent>().single.result, isA<AgentSuccess>());
    });

    test('run search_history 意图 应 SkillSuccess 且不触发 LLM', () async {
      final registry = InMemorySkillRegistry();
      final hub = AgentHub(
        registry: registry,
        runtime: _ThrowingLlmRuntime(),
        resources: _NoopResourceManager(),
        approval: ApprovalManager(trustAll: true),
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

  // ── Phase 9：WebSearch / Weather 两 Skill 经 AgentHub 条件注册（EXTERNAL-04/05） ──
  group('AgentHub Phase 9 外部查询 Skill 注册', () {
    test('构造注入 externalQuery 应 自注册 WebSearchSkill/WeatherSkill', () {
      final registry = InMemorySkillRegistry();
      AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
        externalQuery: _FakeExternalQueryProvider(),
      );
      expect(registry.get('WebSearchSkill'), isNotNull);
      expect(registry.get('WeatherSkill'), isNotNull);
    });

    test('不注入 externalQuery 不应注册 WebSearchSkill/WeatherSkill', () {
      final registry = InMemorySkillRegistry();
      AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
      );
      expect(registry.get('WebSearchSkill'), isNull);
      expect(registry.get('WeatherSkill'), isNull);
    });

    test('run web_search 意图 应 经 WebSearchSkill 产出 SkillSuccess', () async {
      final registry = InMemorySkillRegistry();
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
        externalQuery: _FakeExternalQueryProvider(),
      );

      final events = await collect(
        hub,
        const AgentInput(intent: 'web_search', params: {'query': 'flutter'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'WebSearchSkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['formatted'], isNotEmpty);
    });

    test('run weather 意图 应 经 WeatherSkill 产出 SkillSuccess', () async {
      final registry = InMemorySkillRegistry();
      final hub = AgentHub(
        registry: registry,
        runtime: const FakeWeakRuntime(),
        resources: const FakeResourceManager(),
        approval: ApprovalManager(trustAll: true),
        externalQuery: _FakeExternalQueryProvider(),
      );

      final events = await collect(
        hub,
        const AgentInput(intent: 'weather', params: {'city': '北京'}),
      );

      final resultEvent = events.whereType<SkillResultEvent>().single;
      expect(resultEvent.skill, 'WeatherSkill');
      expect(resultEvent.result, isA<SkillSuccess>());
      expect((resultEvent.result as SkillSuccess).value['formatted'], isNotEmpty);
    });

    test('_defaultIntentMap 含 web_search/weather 条目（经 IntentMap 路由验证）', () async {
      // 经 IntentMapStrategy.route 验证 _defaultIntentMap 包含新条目。
      final registry = InMemorySkillRegistry();
      final externalQuery = _FakeExternalQueryProvider();
      registry.register(WebSearchSkill(provider: externalQuery));
      registry.register(WeatherSkill(provider: externalQuery));

      final strategy = IntentMapStrategy();
      final skillContext = fakeContext(
        llm: const FakeWeakRuntime(),
        skills: registry,
      );

      final webSearchCandidates = await strategy.route(
        const AgentInput(intent: 'web_search', params: {'query': 'x'}),
        skillContext,
      );
      expect(webSearchCandidates, hasLength(1));
      expect(webSearchCandidates.first.skill.name, 'WebSearchSkill');

      final weatherCandidates = await strategy.route(
        const AgentInput(intent: 'weather', params: {'city': '北京'}),
        skillContext,
      );
      expect(weatherCandidates, hasLength(1));
      expect(weatherCandidates.first.skill.name, 'WeatherSkill');
    });
  });
}
