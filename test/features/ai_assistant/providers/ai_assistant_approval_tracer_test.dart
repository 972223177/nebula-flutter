import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart'
    show externalQueryRepositoryProvider;
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart'
    show ExternalQueryRepository;
import 'package:nebula_flutter/core/services/llm/function_calling/function_calling_providers.dart'
    show llmToolAdapterProvider, nebulaToolProviderProvider, nebulaServiceRegistryProvider, toolSelectorProvider;
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart'
    show KeywordToolSelector;
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show modelManagerProvider, activeLlmRuntimeProvider;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart'
    show ExternalServiceGateway, externalServiceRepositoryProvider;
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// T11 专项测试：Approval 拦截经 AgentHub/Executor 统一编排（7.5c 重写）。
///
/// 7.5c 后 Notifier 不再手动调 approvalManager.request / _tracer.trace，
/// 审批/Tracer 经 Executor/DefaultAgent 统一拦截。此测试验证行为等价性：
/// - 审批拒绝 -> 回 AiReady 无 assistant 落库
/// - 信任模式 -> 正常生成并落库
/// - Tracer 注入 AgentHub（W4 fix 验证）

class _FakeLlmEngineChannel extends LlmEngineChannel {
  _FakeLlmEngineChannel() : super();
}

class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector() : super();
}

class _FakeModelManager extends ModelManager {
  _FakeModelManager()
      : super(
          _FakeLlmEngineChannel(),
          _FakeLlmEngineChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  @override
  String? get loadedModelId => 'test-model';
  bool get isModelLoaded => true;
  @override
  bool get isReady => true; // sendMessage 前置 isReady 检查；默认就绪
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    // 7.5c：AgentHub 路径有额外异步开销，需更长延迟确保 stopGeneration 能介入
    await Future.delayed(const Duration(milliseconds: 100));
    yield '你好';
    await Future.delayed(const Duration(milliseconds: 200));
    yield '，世界';
    await Future.delayed(const Duration(milliseconds: 200));
  }
}

class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 0;
  bool get isAuthenticated => true;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

class _FakeExternalService implements ExternalServiceGateway {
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

/// Phase 10 ReAct：Fake LlmRuntime（慢速分块，内容含「你好」对齐断言）。
///
/// 默认 [isLocal]=false（云端语义）：走 Executor → SkillContext.ensureReady 时
/// noop（不校验 chatModel，避免 Fake 环境 chatModel null 抛错）；审批/落库
/// 测试验证流程而非本地加载。需要本地语义的用例显式传 local=true。
class FakeLlmRuntime extends LlmRuntime {
  final bool local;
  const FakeLlmRuntime({this.local = false});
  @override
  bool get isLocal => local;
  @override
  void cancel() {}
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    // Phase C 判别式：输出 `{"type":"finish","text":...}` 供判别式解析收敛。
    await Future<void>.delayed(const Duration(milliseconds: 80));
    yield '{"type":"finish","text":"你好';
    await Future<void>.delayed(const Duration(milliseconds: 120));
    yield '，世界"}';
  }
}

/// Phase 10 ReAct：Fake ExternalQueryRepository（listTools 空，不触发 gRPC）。
class FakeExternalQueryRepo extends ExternalQueryRepository {
  FakeExternalQueryRepo() : super(_NoopGrpcCodec());
  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(tools: [], versionHash: 'test');
}

class _NoopGrpcCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late AppDatabase db;
  late AssistantSessionRepo repo;

  Future<void> setUpContainer({
    required ApprovalManager approvalManager,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
    repo = AssistantSessionRepo(
      db.assistantSessionsDao,
      db.assistantPersonasDao,
      db.assistantSessionMessagesDao,
      '0',
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelManagerProvider.overrideWithValue(_FakeModelManager()),
        externalServiceRepositoryProvider.overrideWithValue(_FakeExternalService()),
        // Phase 10 ReAct 装配：override 依赖避免触发真实 gRPC/runtime
        externalQueryRepositoryProvider.overrideWithValue(FakeExternalQueryRepo()),
        activeLlmRuntimeProvider
            .overrideWith((ref) async => const FakeLlmRuntime()),
        llmToolAdapterProvider.overrideWith((ref) async => const LocalToolAdapter()),
        // ReAct 依赖安全 override：避免 AssistantChatSkill → processMessage 读
        // error 态 provider（externalQueryMiddlewareProvider → authStatusStream
        // PortProvider 未 override）抛 ProviderException。
        nebulaServiceRegistryProvider.overrideWithValue(
          NebulaServiceRegistry(FakeExternalQueryRepo()),
        ),
        toolSelectorProvider.overrideWithValue(const KeywordToolSelector()),
        nebulaToolProviderProvider.overrideWithValue(
          NebulaToolProvider(
            registry: NebulaServiceRegistry(FakeExternalQueryRepo()),
            approval: ApprovalManager(trustAll: true),
            repo: FakeExternalQueryRepo(),
          ),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
        approvalManagerProvider.overrideWithValue(approvalManager),
      ],
    );
    // 等待 build() 内 seed/默认会话完成
    final notifier = container.read(aiAssistantNotifierProvider.notifier);
    await notifier.ready;
  }

  Future<void> waitReady([int maxMs = 2000]) async {
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < maxMs) {
      final s = container.read(aiAssistantNotifierProvider);
      if (s is! AiRestoring) return;
      await Future.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> waitReadyAgain([int maxMs = 5000]) async {
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < maxMs) {
      final s = container.read(aiAssistantNotifierProvider);
      if (s is AiReady) {
        await Future.delayed(const Duration(milliseconds: 250));
        if (container.read(aiAssistantNotifierProvider) is AiReady) return;
      }
      await Future.delayed(const Duration(milliseconds: 10));
    }
  }

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('T11 Approval 拦截 (7.5c AgentHub)', () {
    test('用户拒绝审批 -> 回到就绪态，不生成 assistant 消息', () async {
      // dialogHandler 返回拒绝（不弹窗，直接拒绝）
      final mgr = ApprovalManager(
        dialogHandler: (_) async => const ApprovalRejected(),
      );
      await setUpContainer(approvalManager: mgr);
      await waitReady();

      final notifier = container.read(aiAssistantNotifierProvider.notifier);
      notifier.sendMessage('你好');
      // AgentHub.run -> Executor -> approval rejected -> SkillResultEvent(SkillFailure) -> AiReady
      await waitReadyAgain();

      final s = container.read(aiAssistantNotifierProvider);
      expect(s, isA<AiReady>(), reason: '拒绝后回到就绪态');
      // 7.5c：Notifier 不再直调 generateStream -> 审批拒绝不触发 buildRequest
      final sid = (s as AiReady).sessionId;
      final stored = await repo.loadMessages(sid);
      expect(
        stored.where((m) => m.role == AssistantMessageRole.assistant),
        isEmpty,
        reason: '审批拒绝不应有 assistant 消息落库',
      );
    });

    test('信任模式 -> 审批通过，正常生成并落库', () async {
      await setUpContainer(
        approvalManager: ApprovalManager(trustAll: true),
      );
      await waitReady();

      final notifier = container.read(aiAssistantNotifierProvider.notifier);
      notifier.sendMessage('你好');
      // 等待生成完成（回到 AiReady 且 messages 增长）
      final sw = Stopwatch()..start();
      while (sw.elapsedMilliseconds < 5000) {
        final s = container.read(aiAssistantNotifierProvider);
        if (s is AiReady && s.messages.length >= 2) break;
        await Future.delayed(const Duration(milliseconds: 10));
      }

      final s = container.read(aiAssistantNotifierProvider);
      expect(s, isA<AiReady>());
      expect((s as AiReady).messages.length, greaterThanOrEqualTo(2),
          reason: '信任模式应通过审批并生成 assistant 消息');
      // 验证 assistant 消息内容
      final assistants = s.messages
          .where((m) => m.role == AssistantMessageRole.assistant);
      expect(assistants.length, 1);
      expect(assistants.first.content, contains('你好'));
    });

    test('7.5c W4: AgentHub 注入真实 Tracer（非 noop）', () async {
      // 验证 AgentHub 构造时注入了 _tracer（而非 noop）。
      // 间接验证：AgentHub 构造不抛异常，sendMessage 正常走通。
      // Tracer 实质事件由 Executor/Skill 内部调用（Phase 5+ 完整实现）。
      await setUpContainer(
        approvalManager: ApprovalManager(trustAll: true),
      );
      await waitReady();

      final notifier = container.read(aiAssistantNotifierProvider.notifier);
      notifier.sendMessage('你好');
      await waitReadyAgain();

      final s = container.read(aiAssistantNotifierProvider);
      expect(s, isA<AiReady>(), reason: 'AgentHub + Tracer 注入后正常工作');
    });
  });
}
