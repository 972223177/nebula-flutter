/// 决策 4 补漏回归（隔离文件）：`_runInference` 的 isReady 防御漏加云端守卫，
/// 导致 always cloud 下发消息误报「模型未加载」。
///
/// 独立成文件原因：ai_assistant_notifier_test.dart 内含带 `Future.delayed` 的
/// Fake（generateStream/generate），走完整生成链的云端测试会触发该文件既有
/// `localContainer.dispose()` 后 ModelProvider build 竞态（Cannot use Ref after
/// disposed）。本文件用完全隔离的 ProviderContainer + memory db 验证，不碰共享
/// 状态，避免破坏既有测试。
library;

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart'
    show externalQueryRepositoryProvider;
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart'
    show
        ExternalQueryRepository,
        ExternalServiceGateway,
        externalServiceRepositoryProvider;
import 'package:nebula_flutter/core/services/llm/function_calling/function_calling_providers.dart'
    show llmToolAdapterProvider, nebulaToolProviderProvider, nebulaServiceRegistryProvider, toolSelectorProvider;
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart'
    show KeywordToolSelector;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/model_readiness.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake 引擎通道（满足 ModelManager 构造依赖）。
class _FakeLlmEngineChannel extends LlmEngineChannel {
  _FakeLlmEngineChannel() : super();
}

/// Fake 平台能力探测。
class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector() : super();
}

/// Fake 模型管理器：isReadyFlag 可变，generateStream 立即完成（无 delayed，避免
/// 残留异步污染；本文件只验证 isReady 防御，不验证流式分块）。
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
  bool isReadyFlag = true;
  @override
  bool get isReady => isReadyFlag;
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    yield '你好';
  }
}

/// Fake TokenManager。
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

/// Fake LlmRuntime：云端语义（isLocal=false），generate 立即完成（无 delayed）。
///
/// [checkStatusReason] 非 null 时 [checkStatus] 返回对应不可用原因（模拟「云端
/// 未配置 Provider」等引导场景）；null（默认）→ available（云端已可用）。
class _FakeLlmRuntime extends LlmRuntime {
  const _FakeLlmRuntime({this.checkStatusReason});

  final LlmUnavailableReason? checkStatusReason;

  @override
  Future<LlmEndpointStatus> checkStatus() async =>
      checkStatusReason == null
          ? const LlmEndpointStatus.available()
          : LlmEndpointStatus.unavailable(checkStatusReason!);

  @override
  bool get isLocal => false;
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
    yield '{"type":"finish","text":"你好"}';
  }
}

/// Fake ExternalQueryRepository（listTools 空，不触发 gRPC）。
class _FakeExternalQueryRepo extends ExternalQueryRepository {
  _FakeExternalQueryRepo() : super(_NoopGrpcCodec());
  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async =>
      ListToolsResult(tools: [], versionHash: 'test');
}

/// Noop GrpcCodec（ExternalQueryRepository 构造依赖）。
class _NoopGrpcCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake ExternalServiceGateway（listTools 空）。
class _FakeExternalService implements ExternalServiceGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('云端推理模型未就绪 -> 跳过 isReady 防御继续生成（决策 4 补漏）', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    late _FakeModelManager cloudManager;
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelManagerProvider.overrideWithValue(cloudManager = _FakeModelManager()),
        externalServiceRepositoryProvider
            .overrideWithValue(_FakeExternalService()),
        externalQueryRepositoryProvider
            .overrideWithValue(_FakeExternalQueryRepo()),
        activeLlmRuntimeProvider
            .overrideWith((ref) async => const _FakeLlmRuntime()),
        llmToolAdapterProvider.overrideWith((ref) async => const LocalToolAdapter()),
        // ReAct 依赖安全 override：避免 AssistantChatSkill → processMessage 读
        // error 态 provider（externalQueryMiddlewareProvider → authStatusStream
        // PortProvider 未 override）抛 ProviderException。
        nebulaServiceRegistryProvider.overrideWithValue(
          NebulaServiceRegistry(_FakeExternalQueryRepo()),
        ),
        toolSelectorProvider.overrideWithValue(const KeywordToolSelector()),
        nebulaToolProviderProvider.overrideWithValue(
          NebulaToolProvider(
            registry: NebulaServiceRegistry(_FakeExternalQueryRepo()),
            approval: ApprovalManager(trustAll: true),
            repo: _FakeExternalQueryRepo(),
          ),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
        approvalManagerProvider
            .overrideWithValue(ApprovalManager(trustAll: true)),
      ],
    );
    addTearDown(container.dispose);
    cloudManager.isReadyFlag = false; // 云端不依赖本地模型就绪

    final notifier = container.read(aiAssistantNotifierProvider.notifier);
    await notifier.ready;
    await notifier.sendMessage('你好');

    // 修复生效：云端跳过 isReady 防御 → 走完整生成链最终 AiReady；
    // 若修复失效会设「模型未加载」AiError（状态停在 AiError）。
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < 5000) {
      final s = container.read(aiAssistantNotifierProvider);
      if (s is AiError) {
        fail('云端推理 isReady=false 不应报「模型未加载」: ${s.errorMessage}');
      }
      if (s is AiReady) return; // 生成完成，通过
      await Future.delayed(const Duration(milliseconds: 10));
    }
    fail('云端推理超时未回到 AiReady');
  });

  test('云端意图但未配置 AI Provider 应 引导去 AI 服务配置（不显示占位未实现）', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    late _FakeModelManager cloudManager;
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelManagerProvider
            .overrideWithValue(cloudManager = _FakeModelManager()),
        externalServiceRepositoryProvider
            .overrideWithValue(_FakeExternalService()),
        externalQueryRepositoryProvider
            .overrideWithValue(_FakeExternalQueryRepo()),
        // 云端 runtime（isLocal=false）但**未配置** Provider：fake runtime 的
        // checkStatus 报 noProviderConfigured（判定由 runtime 真实实现决定）。
        activeLlmRuntimeProvider.overrideWith(
          (ref) async => const _FakeLlmRuntime(
            checkStatusReason: LlmUnavailableReason.noProviderConfigured,
          ),
        ),
        llmToolAdapterProvider.overrideWith((ref) async => const LocalToolAdapter()),
        nebulaServiceRegistryProvider.overrideWithValue(
          NebulaServiceRegistry(_FakeExternalQueryRepo()),
        ),
        toolSelectorProvider.overrideWithValue(const KeywordToolSelector()),
        nebulaToolProviderProvider.overrideWithValue(
          NebulaToolProvider(
            registry: NebulaServiceRegistry(_FakeExternalQueryRepo()),
            approval: ApprovalManager(trustAll: true),
            repo: _FakeExternalQueryRepo(),
          ),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
        approvalManagerProvider
            .overrideWithValue(ApprovalManager(trustAll: true)),
      ],
    );
    addTearDown(container.dispose);
    cloudManager.isReadyFlag = false; // 云端场景本地模型未就绪，走云端判定

    final notifier = container.read(aiAssistantNotifierProvider.notifier);
    await notifier.ready;

    // 修复生效：云端未配置 → modelReady 为 Error（引导去 AI 服务配置），
    // 而非「云端天然就绪 setOk」后在推理时撞占位 runtime 的「未实现」。
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < 5000) {
      final ready = container.read(modelReadyProvider);
      if (ready is ModelReadyError) {
        expect(ready.guide, AiErrorGuide.goToAiProviders);
        expect(ready.message, contains('云端 AI 服务'));
        return;
      }
      await Future.delayed(const Duration(milliseconds: 10));
    }
    fail('云端未配置未触发 ModelReadyError 引导');
  });
}
