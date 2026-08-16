/// 「local 模式发消息不推理」回归（隔离文件）：AgentHub 漏传 chatModel ->
/// SkillContext.ensureReady(chatModel: null) -> local runtime 抛 StateError ->
/// Executor 静默跳过 Skill（无推理、无错误提示、瞬间回 AiReady）。
///
/// 验证 A 修复：懒装载成功后 notifier 记录 chatModel 并重建 AgentHub，
/// ensureReady 收到非空 chatModel 且推理真实发生（落库 assistant 消息）。
///
/// 独立成文件原因：与 cloud_ready 同理，避免主测试文件共享容器的
/// dispose 竞态；Fake local runtime 采用「严格语义」（chatModel 为 null 即抛，
/// 不含 isChatLoaded 幂等短路），确保本测试专测 A 注入（B 短路由
/// llamadart_runtime_test.dart 单测覆盖）。
library;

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
    show llmToolAdapterProvider;
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/llm/rag/assistant_session_message.dart'
    show AssistantMessageRole;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake 引擎通道（满足 ModelManager 构造依赖）。
class _FakeLlmEngineChannel extends LlmEngineChannel {
  _FakeLlmEngineChannel() : super();
}

/// Fake 平台能力探测。
class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector() : super();
}

/// 本地语义 Fake ModelManager：isReadyFlag 初始 false，由 Fake
/// resourceManager.ensureChatLoaded 联动置 true（复刻装载成功）。
class _LocalSemanticsModelManager extends ModelManager {
  _LocalSemanticsModelManager()
      : super(
          _FakeLlmEngineChannel(),
          _FakeLlmEngineChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  bool isReadyFlag = false;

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
    yield '摘要'; // 仅供压缩器消费，不影响推理主链路
  }
}

/// Fake resourceManager：记录 ensureChatLoaded 收到的模型并联动 manager 就绪。
class _RecordingResourceManager implements LocalLlmResourceManager {
  _RecordingResourceManager(this._manager);

  final _LocalSemanticsModelManager _manager;
  ModelInfo? lastEnsureChatModel;

  @override
  bool get isChatLoaded => _manager.isReadyFlag;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    lastEnsureChatModel = model;
    _manager.isReadyFlag = true; // 复刻装载成功联动
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 严格语义 Fake local runtime：chatModel 为 null 即抛（复刻修复前真实
/// LlamadartRuntime 行为，不含 B 幂等短路），非空记录后放行 generate。
class _StrictLocalRuntime extends LlmRuntime {
  ModelInfo? lastChatModel;

  @override
  bool get isLocal => true;

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    if (chatModel == null) throw StateError('未配置聊天模型');
    lastChatModel = chatModel;
  }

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

/// Fake 扫描 Notifier：直接返回含 m1 的扫描结果。
class _FakeScanNotifier extends ModelScanNotifier {
  @override
  ModelScanState build() => const ModelScanDone([
        ScannedModel(
          id: 'm1',
          fileName: 'm1.gguf',
          sizeBytes: 1024,
          sha256: 'x',
        ),
      ]);
}

/// Fake 模型配置 Notifier：aiEnabled + 默认模型 m1 已下载。
class _FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'm1',
        downloadedIds: ['m1'],
      );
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

/// Fake AuthPort（core 依赖反转后，external_query 链经 authPortProvider 取 uid）。
class _FakeAuthPort implements AuthPort {
  @override
  AuthStatus get authStatus => AuthStatus.authenticated;

  @override
  Stream<AuthStatus> get authStatusStream => const Stream.empty();

  @override
  Future<void> checkAuth() async {}

  @override
  Future<void> onTokenInvalid() async {}

  @override
  Future<void> handleTokenInvalid() async {}

  @override
  String? getToken() => 'fake';

  @override
  int? getCurrentUserId() => 0;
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
  test('local 懒装载成功后推理应携带 chatModel 并真实生成回复', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final manager = _LocalSemanticsModelManager();
    final resMgr = _RecordingResourceManager(manager);
    final localRuntime = _StrictLocalRuntime();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authPortProvider.overrideWithValue(_FakeAuthPort()),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelManagerProvider.overrideWithValue(manager),
        modelScanNotifierProvider.overrideWith(_FakeScanNotifier.new),
        modelProviderProvider.overrideWith(_FakeModelProvider.new),
        localLlmResourceManagerProvider.overrideWithValue(resMgr),
        externalServiceRepositoryProvider
            .overrideWithValue(_FakeExternalService()),
        externalQueryRepositoryProvider
            .overrideWithValue(_FakeExternalQueryRepo()),
        activeLlmRuntimeProvider.overrideWith((ref) async => localRuntime),
        llmToolAdapterProvider.overrideWith((ref) async => const LocalToolAdapter()),
        sharedPreferencesProvider.overrideWithValue(prefs),
        approvalManagerProvider
            .overrideWithValue(ApprovalManager(trustAll: true)),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(aiAssistantNotifierProvider.notifier);
    await notifier.ready;
    await notifier.sendMessage('你好');

    // 修复前：ensureReady(null) 抛 StateError -> Executor 静默跳过 ->
    // 无 assistant 回复、瞬间回 AiReady；修复后：装载 -> chatModel 注入 ->
    // generate -> 落库 -> AiReady。
    AiReady? finalState;
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < 5000) {
      final s = container.read(aiAssistantNotifierProvider);
      if (s is AiError) {
        fail('local 推理不应报错: ${s.errorMessage}');
      }
      if (s is AiReady) {
        finalState = s;
        break;
      }
      await Future.delayed(const Duration(milliseconds: 10));
    }

    // A 注入生效：runtime.ensureReady 收到懒装载的 chatModel（修复前为 null）。
    expect(localRuntime.lastChatModel, isNotNull);
    expect(localRuntime.lastChatModel!.id, 'm1');
    // 装载链：resourceManager 收到 ModelInfo(id=m1)。
    expect(resMgr.lastEnsureChatModel?.id, 'm1');
    // 推理真实发生：落库 assistant 回复（修复前静默无回复）。
    expect(finalState, isNotNull, reason: '推理超时未回到 AiReady');
    expect(
      finalState!.messages
          .any((m) => m.role == AssistantMessageRole.assistant),
      isTrue,
      reason: '应有 assistant 回复消息（修复前 Executor 静默跳过 Skill）',
    );
  });
}
