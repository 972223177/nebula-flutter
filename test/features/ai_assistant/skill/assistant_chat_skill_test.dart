import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/features/ai_assistant/skill/assistant_chat_skill.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';

// ---- Fakes（复用 assistant_service_test.dart 模式） ----

class _FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 可控 generateStream 的 FakeModelManager。
class _StreamFakeModelManager extends ModelManager {
  _StreamFakeModelManager(this._stream)
      : super(
          _FakeLlmEngineChannel(),
          _FakeLlmEngineChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  final Stream<String> _stream;
  int generateCallCount = 0;
  List<LlamaChatMessage>? lastHistory;

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    generateCallCount++;
    lastHistory = history;
    return _stream;
  }
}

class _FakeAssistantSessionRepo implements AssistantSessionStore {
  final List<AssistantSessionMessage> _store = [];

  @override
  Future<List<AssistantSessionMessage>> loadMessages(String sessionId) async =>
      _store.where((m) => m.sessionId == sessionId).toList();

  @override
  Future<void> appendMessage(AssistantSessionMessage message) async {
    _store.add(message);
  }

  @override
  Future<void> appendMessages(List<AssistantSessionMessage> messages) async {
    _store.addAll(messages);
  }
}

class _FakeExternalServiceRepository implements ExternalServiceGateway {
  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(tools: [], versionHash: 'test');

  @override
  Future<CallToolResult> callTool(String name, String arguments) async =>
      CallToolResult(resultJson: '{}', isError: false);

  @override
  Future<ListSkillManifestsResult> listSkills({List<String>? ids}) async =>
      ListSkillManifestsResult(manifests: [], skillsVersionHash: 'test');
}

class _FakeRagRetriever extends RagRetriever {
  _FakeRagRetriever()
      : super(_StreamFakeModelManager(const Stream<String>.empty()));

  @override
  Future<List<AssistantSessionMessage>> retrieve({
    required String query,
    required List<AssistantSessionMessage> candidates,
    int topK = 8,
  }) async =>
      const [];
}

class _NoopLlmRuntime extends LlmRuntime {
  const _NoopLlmRuntime();
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream<String>.empty();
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
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopRegistry implements SkillRegistry {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 已取消的 CancellationToken（用于取消中断测试）。
class _CanceledToken implements CancellationToken {
  @override
  bool get isCanceled => true;
  @override
  void throwIfCanceled() => throw StateError('已取消');
}

// ---- 测试数据 ----

const AssistantPersona _testPersona = AssistantPersona(
  id: 'p1',
  userId: 'u1',
  name: '测试助手',
  description: 'desc',
  systemPrompt: '你是一个测试助手。',
  isBuiltin: true,
  createdAt: 0,
);

AssistantService _buildService() {
  final repo = _FakeAssistantSessionRepo();
  final memory = InSessionMemoryStore(repo, sessionId: 's1');
  return AssistantService(
    contextBuilder: const LlmContextBuilder(),
    retriever: _FakeRagRetriever(),
    memoryStore: memory,
    modelManager: _StreamFakeModelManager(const Stream<String>.empty()),
    sessionRepo: repo,
    externalRepo: _FakeExternalServiceRepository(),
  );
}

SkillContext _noopContext({CancellationToken? cancel}) => SkillContext(
      llm: const _NoopLlmRuntime(),
      tools: const ToolRuntime.noop(),
      resources: _NoopResourceManager(),
      skills: _NoopRegistry(),
      tracer: const AgentTracer.noop(),
      cancel: cancel ?? const CancellationToken.noop(),
    );

void main() {
  group('AssistantChatSkill 元数据', () {
    final skill = AssistantChatSkill(
      service: _buildService(),
      modelManager: _StreamFakeModelManager(const Stream<String>.empty()),
      sessionId: 's1',
      personaGetter: () => _testPersona,
    );

    test('name 为 assistant_chat', () {
      expect(skill.name, 'assistant_chat');
    });

    test('version 为 1.0.0', () {
      expect(skill.version, '1.0.0');
    });

    test('involvesLLM 为 true', () {
      expect(skill.involvesLLM, isTrue);
    });

    test('requiresApproval 为 true', () {
      expect(skill.requiresApproval, isTrue);
    });

    test('isStreaming 为 true', () {
      expect(skill.isStreaming, isTrue);
    });

    test('riskLevel 为 low', () {
      expect(skill.riskLevel, SkillRiskLevel.low);
    });

    test('inputSchema 含 personaId/query 字段', () {
      expect(skill.inputSchema, isA<SchemaObject>());
      final obj = skill.inputSchema as SchemaObject;
      expect(obj.properties.keys, containsAll(['personaId', 'query']));
    });

    test('outputSchema 含 reply 字段', () {
      expect(skill.outputSchema, isA<SchemaObject>());
      final obj = skill.outputSchema as SchemaObject;
      expect(obj.properties.keys, contains('reply'));
    });
  });

  group('AssistantChatSkill.executeStream', () {
    test('产出 SkillTokenEvent 流 + 末尾 SkillDoneEvent(SkillSuccess)', () async {
      final modelManager = _StreamFakeModelManager(
        Stream.fromIterable(['Hello', ' world', '!']),
      );
      final skill = AssistantChatSkill(
        service: _buildService(),
        modelManager: modelManager,
        sessionId: 's1',
        personaGetter: () => _testPersona,
      );

      final events = <SkillEvent>[];
      await for (final e in skill.executeStream(
        const SkillInput({'personaId': 'p1', 'query': '你好'}),
        _noopContext(),
      )) {
        events.add(e);
      }

      // 应有 3 个 TokenEvent + 1 个 DoneEvent
      final tokens = events.whereType<SkillTokenEvent>().toList();
      expect(tokens.length, 3);
      expect(tokens[0].chunk, 'Hello');
      expect(tokens[1].chunk, ' world');
      expect(tokens[2].chunk, '!');

      // 末尾是 SkillDoneEvent
      expect(events.last, isA<SkillDoneEvent>());
      final done = events.last as SkillDoneEvent;
      expect(done.result, isA<SkillSuccess>());
      expect((done.result as SkillSuccess).value['reply'], 'Hello world!');
      expect((done.result as SkillSuccess).value['personaId'], 'p1');
    });

    test('generateStream 被调用且传入 buildRequest 产出的 messages', () async {
      final modelManager = _StreamFakeModelManager(
        Stream.fromIterable(['回复']),
      );
      final service = _buildService();
      final skill = AssistantChatSkill(
        service: service,
        modelManager: modelManager,
        sessionId: 's1',
        personaGetter: () => _testPersona,
      );

      await for (final _ in skill.executeStream(
        const SkillInput({'personaId': 'p1', 'query': '你好'}),
        _noopContext(),
      )) {
        // 消费流
      }

      expect(modelManager.generateCallCount, 1,
          reason: 'generateStream 应被调用一次');
      expect(modelManager.lastHistory, isNotNull,
          reason: '应传入 buildRequest 产出的 messages');
      expect(modelManager.lastHistory!.isNotEmpty, isTrue,
          reason: 'messages 非空（至少含 system prompt）');
      expect(modelManager.lastHistory!.first.role, LlamaChatRole.system,
          reason: '首条应为 system 消息');
    });

    test('取消令牌在中断流时抛异常', () async {
      final modelManager = _StreamFakeModelManager(
        Stream.fromIterable(['a', 'b', 'c']),
      );
      final skill = AssistantChatSkill(
        service: _buildService(),
        modelManager: modelManager,
        sessionId: 's1',
        personaGetter: () => _testPersona,
      );

      // 使用已取消的 token，应在首个 chunk 检查时抛异常
      expect(
        () async {
          await for (final _ in skill.executeStream(
            const SkillInput({'personaId': 'p1', 'query': '你好'}),
            _noopContext(cancel: _CanceledToken()),
          )) {
            // 不应到达此循环体
          }
        }(),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('AssistantChatSkill.execute（非流式回退）', () {
    test('收集 executeStream 并返回末尾 SkillDoneEvent 的 result', () async {
      final modelManager = _StreamFakeModelManager(
        Stream.fromIterable(['Hello', '!']),
      );
      final skill = AssistantChatSkill(
        service: _buildService(),
        modelManager: modelManager,
        sessionId: 's1',
        personaGetter: () => _testPersona,
      );

      final result = await skill.execute(
        const SkillInput({'personaId': 'p1', 'query': '你好'}),
        _noopContext(),
      );

      expect(result, isA<SkillSuccess>());
      expect((result as SkillSuccess).value['reply'], 'Hello!');
    });
  });

  group('AssistantChatSkill ReAct 路径（Phase 10 CR-01）', () {
    test('ReAct 依赖装配时 executeStream 委托 processMessage', () async {
      final service = _buildReactService();
      final skill = AssistantChatSkill(
        service: service,
        modelManager: _StreamFakeModelManager(Stream.fromIterable(['legacy'])),
        sessionId: 's1',
        personaGetter: () => _testPersona,
      );

      final tokens = <String>[];
      SkillResult? doneResult;
      await for (final event in skill.executeStream(
        const SkillInput({'personaId': 'p1', 'query': '搜索AI'}),
        _noopContext(),
      )) {
        if (event is SkillTokenEvent) tokens.add(event.chunk);
        if (event is SkillDoneEvent) doneResult = event.result;
      }

      // ReAct 路径应产出 processMessage 的结果，而非 modelManager.generateStream
      expect(tokens.join(), contains('搜索到'));
      expect(doneResult, isA<SkillSuccess>());
      expect((doneResult as SkillSuccess).value['reply'], contains('搜索到'));
    });
  });
}

/// 带 ReAct 依赖的 AssistantService（CR-01 测试用）。
AssistantService _buildReactService() {
  final repo = _FakeAssistantSessionRepo();
  final memory = InSessionMemoryStore(repo, sessionId: 's1');
  final extRepo = _ReactFakeRepo();
  final registry = NebulaServiceRegistry(extRepo);
  final provider = NebulaToolProvider(
    registry: registry,
    approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
    repo: extRepo,
  );
  final adapter = _ReactFakeAdapter();
  final runtime = _ReactFakeRuntime();
  return AssistantService(
    contextBuilder: const LlmContextBuilder(),
    retriever: _FakeRagRetriever(),
    memoryStore: memory,
    modelManager: _StreamFakeModelManager(const Stream<String>.empty()),
    sessionRepo: repo,
    externalRepo: extRepo,
    toolProvider: provider,
    toolAdapter: adapter,
    serviceRegistry: registry,
    toolSelector: _AllSelector(),
    llmRuntime: runtime,
  );
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// ReAct Fake repo：listTools 返回一个工具，callTool 返回结果。
class _ReactFakeRepo extends ExternalQueryRepository {
  _ReactFakeRepo() : super(_NoopCodec());
  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(
    tools: [
      Tool(
        name: 'web_search',
        title: '搜索',
        description: '搜索互联网',
        category: 'search',
        inputSchema: '{"type":"object"}',
        outputSchema: '{"type":"object"}',
        riskLevel: RiskLevel.LOW,
        version: '1.0.0',
        requiresUserConsent: false,
      ),
    ],
    cacheTtlSeconds: Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<CallToolResult> callTool(String serviceId, String paramsJson) async =>
      CallToolResult(resultJson: '{"formatted":"搜索到：AI"}', isError: false);
}

class _ReactFakeAdapter extends LLMToolAdapter {
  int parseCount = 0;
  @override
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services) =>
      [{'prompt': '工具：${services.map((s) => s.skillId).join(',')}'}];

  @override
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    await response.forEach((_) {});
    final turn = parseCount;
    parseCount++;
    // 首轮返回工具调用，后续轮返回空（收敛）
    return turn == 0
        ? const [ToolCall(name: 'web_search', arguments: {'query': 'AI'})]
        : const [];
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) =>
      ToolResultMessage(toolName: call.name, output: result.output);
}

class _ReactFakeRuntime implements LlmRuntime {
  int count = 0;
  @override
  bool get isLocal => true;
  @override
  void setTools(List<Map<String, dynamic>> tools) {
    // 本地弱模型 no-op：忽略 tools 走 GBNF（Phase 10 原生 fc 仅云端生效）。
  }
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    count++;
    // 首轮返回工具调用，次轮收敛文本
    return Stream.fromIterable([
      if (count == 1) '{"tool":"svc_web_search","arguments":{"query":"AI"}}',
      if (count > 1) '搜索到：AI',
    ]);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AllSelector implements ToolSelector {
  @override
  List<NebulaService> select(List<NebulaService> services, String userIntent,
          {int topK = 5}) =>
      services;
}
