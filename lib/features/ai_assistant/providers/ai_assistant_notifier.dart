import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart' show Navigator, showDialog;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent_hub.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_dialog.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart' show SkillSuccess;
import 'package:nebula_flutter/core/services/llm/function_calling/function_calling_providers.dart'
    show llmToolAdapterProvider, nebulaServiceRegistryProvider,
        nebulaToolProviderProvider, toolSelectorProvider;
import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart'
    show isCloudRuntime;
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show modelManagerProvider, activeLlmRuntimeProvider, localLlmResourceManagerProvider;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/context_window_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart'
    show globalNavigatorKeyProvider;
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show AgentTracer, CancellationToken;
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/utils/providers.dart' show sharedPreferencesProvider;
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider, skillRegistryProvider;
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart'
    show ModelInfo;
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart'
    show ModelScanDone, ModelScanScanning, ModelScanState, ScannedModel, modelScanNotifierProvider;
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart'
    show ModelLoadException;
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart'
    show ModelProviderReady, modelProviderProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart'
    show ExternalServiceGateway, externalServiceRepositoryProvider;
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/features/ai_assistant/skill/assistant_chat_skill.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/context_compressor.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/input_sanitizer.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_tracer_provider.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart' show modelInfoById;

/// AI 助手对话 Notifier（T7 体系全量迁移版）。
///
/// 职责：持有当前会话状态机，调度 [AssistantSessionRepo]（持久化 SSOT）+
/// [AssistantService]（编排：上下文构造 / 工具回填 / 单源落盘）+
/// [RagRetriever] / [ContextWindowManager]（RAG）+ [ContextCompressor]（历史压缩）。
///
/// 7.5c：推理经 [AgentHub.run] 唯一入口编排，审批/Tracer/取消经 Executor 统一拦截。
///
/// 模型基于 T7 [AssistantPersona] / [AssistantSessionMessage]。
///
/// 注：[CharacterRole] 仍由播种层（[CharacterRoleRepo]）活跃使用，并非废弃。
/// 旧 [AiMessage] 模型与 [AiChatHistoryRepo] 已在本次重构中移除，活跃链路统一
/// 切到 [AssistantSessionMessage] / [AssistantSessionRepo]，本 Notifier 与编排层
/// 均不再引用任何旧模型。
///
/// 说明：Riverpod 3.3.2 已移除 `FamilyNotifier`，本 Notifier 改为单例
/// [NotifierProvider]（AI 助手当前为单会话，默认 session 由 [AssistantSessionRepo]
/// 内部 ensureDefaultSession 确定，无需 family 参数）。
final aiAssistantNotifierProvider =
    NotifierProvider<AIAssistantNotifier, AiChatState>(
  AIAssistantNotifier.new,
);

/// 推理就绪失败原因（本地装载流程的内部信号，非 UI 状态）。
///
/// 本地推理在真正装载 chat 模型前按原因分级；云端推理天然就绪（不入失败路径）。
/// 仅 [AIAssistantNotifier] 内部使用——[._tryAutoLoadChatModel] 返回以区分原因，
/// 经 [._modelErrorState] 映射为 [AiError] + [AiErrorGuide]；**不暴露给业务层**
/// （业务层只消费 [AiChatState]，用 `state is AiError` 判定就绪成败）。
/// - [success] → 就绪，可继续（进入 chat 态或发送消息）；
/// - [noDefaultModel] / [notDownloaded] → 引导去「设置 → 模型设置」配置/下载；
/// - [insufficientMemory] → 引导清理运存腾出空间；
/// - [scanFailed] / [loadError] → 通用错误（含重试）。
enum LlmReadyResult {
  success,
  noDefaultModel,
  notDownloaded,
  insufficientMemory,
  scanFailed,
  loadError,
}

/// 部分流式文本 Provider（H2 review 修复）定义在 [aiAssistantPartialTextProvider]。
class AIAssistantNotifier extends Notifier<AiChatState> {
  // 依赖（scopedBuild 内构造）
  late AssistantSessionRepo _repo;
  late AssistantService _service;
  late RagRetriever _ragRetriever;
  late ContextWindowManager _contextWindow;
  late InSessionMemoryStore _memoryStore;
  late ContextCompressor _compressor;
  late ModelManager _modelManager;
  late LlmContextBuilder _contextBuilder;
  late ExternalServiceGateway _externalService;
  late   AgentTracer _tracer;
  AgentHub? _agentHub;

  /// 组合根注册后的 SkillRegistry（提升存储）：装载 chat 模型后
  /// [_rebuildAgentHub] 需复用同一 registry 重建 hub。
  SkillRegistry? _skillRegistry;

  /// 最近成功装载的 chat 模型：注入 [AgentHub] -> SkillContext.ensureReady，
  /// 供 local runtime（LlamadartRuntime）按需装载/幂等复用。
  /// null 时 local runtime 依赖「chat 槽已就绪」幂等短路（B 兜底）。
  ModelInfo? _chatModel;

  static final _log = const AiSmartReplyLog('AIAssistantNotifier');

  // 当前会话
  String _sessionId = '';
  AssistantPersona? _currentPersona;
  final List<AssistantSessionMessage> _messages = [];

  // 并发安全：串行化所有写会话操作（send/regenerate/delete/clear/compress）
  Future<void> _serial = Future.value();
  // 代际令牌：屏蔽已取消的异步推理结果
  int _idToken = 0;
  // 生命周期守卫：dispose 后拒绝所有副作用
  bool _disposed = false;
  // 当前流式订阅（消费 AgentEvent 流）
  StreamSubscription<AgentEvent>? _currentSubscription;
  // 真实取消令牌（D-10：stopGeneration 调 cancel() 经 Executor throwIfCanceled 传播）
  _RealCancellationToken? _cancelToken;
  // 压缩 debounce Timer（D-11：3s 延迟触发 _maybeCompress，避免占用主推理队列）
  Timer? _compressTimer;

  // 初始化完成信号：_seedAndInit 完成后 complete，供测试/调用方 await，
  // 避免 build() 中 unawaited(_seedAndInit()) 与 tearDown 关闭 db 的竞态。
  final Completer<void> _seedCompleter = Completer<void>();

  /// 串行化写操作，避免并发写会话产生竞态。
  Future<void> _runSerialized(Future<void> Function() op) {
    final prev = _serial;
    final completer = Completer<void>();
    _serial = completer.future;
    return prev.then((_) async {
      try {
        await op();
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    });
  }

  @override
  AiChatState build() {
    // scopedBuild 逻辑（family 参数 = sessionId，仅做标识）
    final db = ref.watch(appDatabaseProvider);
    _modelManager = ref.watch(modelManagerProvider);
    _externalService = ref.watch(externalServiceRepositoryProvider);
    _contextBuilder = const LlmContextBuilder();
    _tracer = ref.watch(aiAssistantTracerProvider);
    // 声明式订阅本地资源管理器：让其在 notifier 首次构建（build 帧内）就绪。
    // 若不声明依赖，_buildAgentHub 会在 activeLlmRuntimeProvider resolve 的
    // `ref.listen` 回调里**首次** `ref.read` 它（含 OOM 监控副作用）→ 首建 setValue
    // 传播 → UncontrolledProviderScope 在 build 期被 markNeedsBuild → 抛
    // 「setState during build」（实测：always cloud 必现）。ref.watch 建立真实依赖，
    // 首建发生在 build 帧内且无 watcher 竞态，listen 回调再 read 不再首建。
    ref.watch(localLlmResourceManagerProvider);

    // T11：审批桥接--经 globalNavigatorKeyProvider 弹 ApprovalDialog（仿
    // smart_reply_provider），使人格化聊天首调经 ApprovalManager 决策。
    // 涉 LLM 的 AssistantChatSkill（involvesLLM=true）默认需审批；
    // 全局信任 / 永久信任模式直接放行。
    ref.read(approvalManagerProvider).dialogHandler = (call) async {
      final navCtx = ref.read(globalNavigatorKeyProvider).currentContext;
      if (navCtx == null) return const ApprovalRejected();
      final decision = await showDialog<ApprovalDecision>(
        context: navCtx,
        builder: (_) => ApprovalDialog(
          call: call,
          onResult: (d) => Navigator.of(navCtx).pop(d),
        ),
      );
      return decision ?? const ApprovalRejected();
    };

    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

    _repo = AssistantSessionRepo(
      db.assistantSessionsDao,
      db.assistantPersonasDao,
      db.assistantSessionMessagesDao,
      userId,
    );

    // 确保内置人格播种 + 默认会话存在（T10.1）
    _seedAndInit();

    ref.onDispose(() {
      _disposed = true;
      _currentSubscription?.cancel();
      _compressTimer?.cancel();
    });

    return const AiRestoring();
  }

  Future<void> _seedAndInit() async {
    if (_disposed) {
      if (!_seedCompleter.isCompleted) _seedCompleter.complete();
      return;
    }
    _log.info('_seedAndInit start userId=${_repo.userId}');
    try {
      await _repo.seedBuiltinPersonas();
      _log.info('seedBuiltinPersonas done');
      _sessionId = await _repo.ensureDefaultSession();
      _memoryStore = InSessionMemoryStore(_repo, sessionId: _sessionId);
      _ragRetriever = RagRetriever(_modelManager);
      _contextWindow = ContextWindowManager();
      // P2 修复：摘要跟随激活 runtime（cloud 云端 / local 本地），同步读
      // `.value`，未就绪返回 null 由 compressor 跳过本轮压缩。
      _compressor = ContextCompressor(
        () => ref.read(activeLlmRuntimeProvider).value,
      );
      // Phase 10 ReAct 依赖（wire 进 AssistantService.processMessage）：
      // 经组合根装配 NebulaToolProvider / LLMToolAdapter / NebulaServiceRegistry /
      // ToolSelector / 激活 LlmRuntime。
      //
      // **非阻塞**：adapter 与 runtime 为 FutureProvider，测试环境或 runtime 未
      // 就绪时 `.future` 可能永不 resolve，导致 `_seedAndInit` 挂起（回归）。
      // 因此用 `activeLlmRuntimeProvider` 的**当前同步值**（有则用，无则降级 null），
      // 不 await 未就绪的 future。runtime/adapter 为 null 时 ReAct 不可用，
      // AssistantChatSkill 自动回落 legacy 文本路径；toolProvider/registry/
      // selector 是同步 Provider 可安全注入。
      // Phase 10 ReAct 装配（生产代码优先：用户消息走 ReAct 工具调用管线）。
      // **全懒加载**：所有 ReAct 依赖（toolProvider/registry/selector/runtime/
      // adapter）经 getter/loader 注入，**仅在 processMessage 首次调用时触发**，
      // 不在构造时 ref.read 任何 provider（避免 notifier 初始化触发真实 gRPC/
      // runtime 副作用，卡测试 state）。
      _service = AssistantService(
        sessionRepo: _repo,
        memoryStore: _memoryStore,
        modelManager: _modelManager,
        contextWindowManager: _contextWindow,
        contextBuilder: _contextBuilder,
        retriever: _ragRetriever,
        externalRepo: _externalService,
        // AI-SPEC §7 可观测性：注入 ReAct 链路 tracer（react.turn/tool_call 采集）
        tracer: _tracer,
        reactToolProviderGetter: () => ref.read(nebulaToolProviderProvider),
        reactRegistryGetter: () => ref.read(nebulaServiceRegistryProvider),
        reactSelectorGetter: () => ref.read(toolSelectorProvider),
        reactRuntimeLoader: () => ref.read(activeLlmRuntimeProvider.future),
        reactAdapterLoader: () => ref.read(llmToolAdapterProvider.future),
      );

      // 7.5c：构造 AgentHub（唯一编排入口，D-01）
      // 推理运行时统一走 activeLlmRuntimeProvider（local/cloud 策略解析后的激活
      // runtime），替换原"永远本地"的 llmRuntimeProvider 死入口——否则用户在
      // 设置里选云端策略完全不生效（实测问题）。
      //
      // Skill 注册收敛到共享 skillRegistryProvider（keepAlive 单例）：
      // manifest 动态 skill 与代码版 skill 同实例，Agent/Executor 零改动即可
      // 调用动态 skill（动态化端到端打通）。原独立 InMemorySkillRegistry 使
      // manifest 注册的 skill 对 AI 助手 AgentHub 不可见（分裂遗留）。
      final db = ref.read(appDatabaseProvider);
      final registry = ref.read(skillRegistryProvider);
      registry.register(AssistantChatSkill(
        service: _service,
        modelManager: _modelManager,
        sessionId: _sessionId,
        personaGetter: () => _currentPersona!,
      ));
      registry.register(ReplySkill(messages: db.messagesDao));
      registry.register(SearchHistorySkill(messages: db.messagesDao));
      // 提升存储：装载 chat 模型后 [_rebuildAgentHub] 需复用同一 registry。
      _skillRegistry = registry;
      // 激活 runtime 变更（策略/默认 Provider 切换）时重建 AgentHub，确保实时生效。
      // 依赖（localLlmResourceManagerProvider 等）已在 build() 声明式订阅，
      // 此处回调不再触发首建（避免 build 期 setState 竞态）。
      ref.listen(activeLlmRuntimeProvider, (_, _) {
        // runtime 变更（策略/默认 Provider 切换）时重建 AgentHub（同步，非阻塞）。
        // 保持同步以保证 _agentHub 及时生效（异步延后会令 ready 后立即发消息时
        // _agentHub 仍为 null，报「AI 推理引擎未就绪」）。
        _rebuildAgentHub();
      });
      _rebuildAgentHub();

      // 当前人格：SP 持久化（key 切换为 persona id），默认取内置 default
      final prefs = ref.read(sharedPreferencesProvider);
      final savedPersonaId = prefs.getString('ai_assistant_current_persona');
      final personas = await _repo.loadPersonas();
      _log.info(
        'loadPersonas returned ${personas.length} (savedPersonaId=$savedPersonaId)',
      );
      if (personas.isEmpty) {
        _log.warning('personas empty -> AiError(人格加载失败)');
        state = AiError(
          sessionId: _sessionId,
          messages: const [],
          errorMessage: '人格加载失败',
          character: const AssistantPersona(
            id: 'builtin_default',
            userId: '0',
            name: '小星',
            createdAt: 0,
          ),
        );
        return;
      }
      _currentPersona = personas.firstWhere(
        (p) => p.id == savedPersonaId,
        orElse: () => personas.firstWhere(
          (p) => p.id == 'builtin_default',
          orElse: () => personas.first,
        ),
      );

      await _loadSession();
    } catch (e, st) {
      // 关键修复：原 try 无 catch，异常导致 try 中断 + finally complete ready，
      // 但 state 永远停留在 AiRestoring（"正在恢复对话"卡死，UI 一直转），
      // 用户无法恢复（onRetry 只在 AiError 显示，AiRestoring 无入口）。
      // 改为：异常时设 AiError 暴露给用户，让 onRetry 可用 + 排查具体原因。
      // _runSerialized 内的 unawaited(_ensureChatLoaded) 自身有 try-catch 不会冒到此处；
      // 抛出源通常是 _repo DAO（loadPersonas/loadMessages/ensureDefaultSession）。
      _log.error('_seedAndInit failed: $e\n$st');
      if (!_disposed) {
        state = AiError(
          // catch 分支不依赖 _sessionId（异常可能在线 201 赋值前触发，
          // 引用未初始化字段会 LateInitializationError 二次冒泡，再被外层吞，
          // 回到 state 永远 AiRestoring 的死循环）。用空串兜底：AiError 不按
          // sessionId 业务路由，仅展示给用户用于排查。
          sessionId: '',
          messages: const [],
          errorMessage: 'AI 助手初始化失败：$e',
          character: const AssistantPersona(
            id: 'builtin_default',
            userId: '0',
            name: '小星',
            createdAt: 0,
          ),
        );
      }
    } finally {
      if (!_seedCompleter.isCompleted) _seedCompleter.complete();
    }
  }

  /// 构造 AgentHub：解析当前激活 runtime（local/cloud 策略结果）注入。
  ///
  /// 统一经 [activeLlmRuntimeProvider] 取激活 [LlmRuntime]（含云端策略生效 +
  /// 切换释放治理），替换已删除的"永远本地" [llmRuntimeProvider] 死入口。
  /// [ref.listen] 在策略/默认 Provider 切换时调用本方法重建，保证实时生效。
  /// 构建 [AgentHub]（**非阻塞**：runtime 未就绪时返回 null，不 await future）。
  ///
  /// 根治「重试卡 AiRestoring」：旧实现 `await ref.read(activeLlmRuntimeProvider.future)`
  /// 在 runtime future 永不 resolve（runtime 未就绪 / 异常态）时令 `_seedAndInit`
  /// 永久挂起，状态停在 AiRestoring。现改为读取当前同步值（`.value`），runtime
  /// 未就绪直接返回 null（AgentHub 暂缺），`_seedAndInit` 正常推进到 AiReady；
  /// runtime 就绪后由 [ref.listen](activeLlmRuntimeProvider) 重建 [AgentHub]。
  AgentHub? _buildAgentHub(SkillRegistry registry) {
    final runtime = ref.read(activeLlmRuntimeProvider).value;
    if (runtime == null) return null; // runtime 未就绪 → 降级（不阻塞初始化）
    return AgentHub(
      registry: registry,
      runtime: runtime,
      resources: ref.read(localLlmResourceManagerProvider),
      approval: ref.read(approvalManagerProvider),
      // 修复「local 模式发消息不推理」：chatModel 注入 SkillContext.ensureReady
      // （local runtime 无 chatModel 会抛 StateError -> Executor 静默跳过 Skill）。
      // 云端 runtime 的 ensureReady 为 noop，忽略该参数。
      chatModel: _chatModel,
      tracer: _tracer,
    );
  }

  /// 重建 [AgentHub]（[_skillRegistry] 就绪前提下）。
  ///
  /// 两个触发点：①激活 runtime 变更（[_seedAndInit] 的 ref.listen）；
  /// ②chat 模型装载成功（[_tryAutoLoadChatModel] 记录 [_chatModel] 后），
  /// 保证懒装载晚于 hub 首建时 chatModel 也能注入。
  void _rebuildAgentHub() {
    final registry = _skillRegistry;
    if (registry == null) return; // registry 未就绪（理论不可达：先赋值再重建）
    _agentHub = _buildAgentHub(registry);
  }

  /// 初始化完成信号：[_seedAndInit] 完成后 resolved，供测试/调用方 await，
  /// 确保 build() 内 unawaited 初始化结束后才操作 db。
  Future<void> get ready => _seedCompleter.future;

  /// 测试用：暴露 memoryStore 以验证三源同步（_loadSession/deleteMessage/regenerate）。
  @visibleForTesting
  InSessionMemoryStore get memoryStoreForTest => _memoryStore;

  Future<void> _loadSession() async {
    if (_disposed || _currentPersona == null) return;

    // 进入即加载：先确保推理就绪（本地切 AiModelLoading 过渡 → 自动加载；
    // 云端天然就绪）。业务层无感——不判 isCloud / 不看返回值，只消费 state：
    // 失败时 [_ensureModelReady] 已按原因设 AiError（去设置 / 清理运存），
    // 此处用 `state is AiError` 判定中止，避免展示欢迎页/历史却实际无法推理。
    await _ensureModelReady();
    if (_disposed || state is AiError) return;

    final history = await _repo.loadMessages(_sessionId);

    if (!_disposed) {
      _messages
        ..clear()
        ..addAll(history);
      // 同步 memoryStore._recent 与 _messages（修复首次推理丢历史，PRD 7.5d item 1）。
      _memoryStore.rebuildFrom(history);
      if (_messages.isEmpty) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: _currentPersona!.name,
          characterEmoji: _currentPersona!.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(_currentPersona!.name),
        );
      } else {
        state = AiReady(
          sessionId: _sessionId,
          messages: List.of(_messages),
          character: _currentPersona!,
        );
      }
    }
  }

  // --- 公共方法（签名保持，内部切 T7 体系） ---

  /// 发送用户消息。
  ///
  /// 生命周期：记录用户消息 -> 启动流式生成 -> 流式更新 partialText ->
  /// 工具标记回填 -> 记录助手消息 -> state 就绪。
  Future<void> sendMessage(String text) async {
    text = text.trim();
    if (text.isEmpty || _currentPersona == null) return;
    // P7-T4 修复：聊天输入在落库/送模型前净化，剥离 Llama 控制 token、
    // 零宽/控制字符，超长截断至 4000，防止 prompt injection 与 context 溢出。
    // 净化后若变空（如纯控制 token）或触发拒绝，与现有空消息早退行为一致，静默返回。
    try {
      text = InputSanitizer().validate(text);
    } on InputRejectedException {
      return;
    }
    if (text.isEmpty || _currentPersona == null) return;

    // 统一就绪（决策 4）：经 [_ensureModelReady] 确保推理就绪——本地未就绪时
    // 自动加载默认模型（切 AiModelLoading 过渡，失败按原因设 AiError 引导），
    // 云端天然就绪（不装本地 GGUF）。业务层无感：不判 isCloud / 不看返回值，
    // 只消费 state——失败时 [_ensureModelReady] 已设 AiError，用 `state is AiError`
    // 判定中止。解决"页面进入立即发消息 vs 后台预加载"的竞争：
    //   - _ensureChatLoaded 后台预加载未完成 → _tryAutoLoadChatModel 等加载完成
    //   - 默认模型已下载但 _ensureChatLoaded 未跑 → 等 scan + 匹配 + ensureChatLoaded
    // 失败（无默认/未下载/路径错误）才设 AiError 引导去「设置 → 模型设置」。
    await _ensureModelReady();
    if (_disposed || state is AiError) return;

    final token = ++_idToken;

    await _runSerialized(() async {
      if (_disposed) return;

      // 1. 记录用户消息（单源落盘经 AssistantService）
      final userMsg = AssistantSessionMessage(
        id: const Uuid().v4(),
        userId: _repo.userId,
        sessionId: _sessionId,
        role: AssistantMessageRole.user,
        content: text,
        tokenCount: estimateTokens(text),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await _service.recordUserMessage(message: userMsg);
      if (_disposed) return;
      _messages.add(userMsg);
      // 记录意图到状态槽（延续意图复用，非延续更新）——架构级延续核心。
      _service.trackTopic(text);
      state = AiGenerating(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
    });

    // 架构级延续归一化：query 是"下一个/继续"等延续词时，注入上一轮 user 意图
    // （_service.normalizeContinuation 用 _messages，此时已含当前 user，倒数第二条
    // user = 上一话题），把跨轮意图推断从模型（0.5B 弱项）转移到代码显式指令。
    // 只影响模型输入；UI / recordUserMessage 仍存原始 text。
    final modelQuery = _service.normalizeContinuation(text, _messages);
    await _runInference(token, modelQuery);
  }

  /// 停止当前生成（取消流式订阅 + 回到就绪态）。
  ///
  /// 7.5c（D-10）：调 [_cancelToken] 真实取消（经 Executor throwIfCanceled 传播
  /// 中断 generateStream），并取消 [_currentSubscription] 订阅。
  Future<void> stopGeneration() async {
    // 先使当前推理代际失效：cancel 后 async* 流仍可能触发 onDone，
    // onDone 内的 _finalizeAssistant 凭 token 校验会直接 early-return，
    // 避免"已停止"却被落库一份 assistant 或把状态切回 AiGenerating。
    _idToken++;
    _cancelToken?.cancel();
    // 取消底层 runtime：本地中断原生引擎流，云端中断 in-flight Dio HTTP/SSE
    // 请求（修复 BLOCKER：此前只 throwIfCanceled 中断 Dart yield 循环，云端
    // Dio 请求不真正取消，资源延迟释放至 receiveTimeout）。
    ref.read(activeLlmRuntimeProvider).value?.cancel();
    await _currentSubscription?.cancel();
    _currentSubscription = null;
    _cancelToken = null;
    if (_disposed) return;
    ref.read(aiAssistantPartialTextProvider.notifier).state = '';
    state = AiReady(
      sessionId: _sessionId,
      messages: List.of(_messages),
      character: _currentPersona!,
    );
  }

  /// 切换当前人格（持久化到 SP）。
  Future<void> selectCharacter(String personaId) async {
    await _runSerialized(() async {
      if (_disposed) return;
      final personas = await _repo.loadPersonas();
      final target = personas.where((p) => p.id == personaId).firstOrNull;
      if (target == null) return;
      _currentPersona = target;

      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString('ai_assistant_current_persona', personaId);

      // 切人格不清空会话（与旧 CharacterRole 行为一致：会话跨角色共享）
      if (_messages.isEmpty) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: target.name,
          characterEmoji: target.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(target.name),
        );
      } else {
        state = AiReady(
          sessionId: _sessionId,
          messages: List.of(_messages),
          character: _currentPersona!,
        );
      }
    });
  }

  /// 清空当前会话历史（持久化层删除，内存清空）。
  Future<void> clearHistory() async {
    await _runSerialized(() async {
      if (_disposed) return;
      await _repo.clearSession(_sessionId);
      _messages.clear();
      _memoryStore.clearRuntime();
      final persona = _currentPersona;
      if (persona != null) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: persona.name,
          characterEmoji: persona.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(persona.name),
        );
      }
    });
  }

  /// 重新生成最后一条助手回复（删除 last assistant，重新推理）。
  Future<void> regenerate() async {
    final token = ++_idToken;

    AssistantSessionMessage? lastUser;
    String? lastUserContent;
    await _runSerialized(() async {
      if (_disposed) return;
      // 找到最后一条 user 消息作为重发输入
      for (var i = _messages.length - 1; i >= 0; i--) {
        if (_messages[i].role == AssistantMessageRole.user) {
          lastUser = _messages[i];
          lastUserContent = _messages[i].content;
          break;
        }
      }
      if (lastUser == null) return;
      state = AiGenerating(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
    });

    if (lastUserContent != null) {
      // WR-06：删除末尾连续 assistant 消息的副作用延迟到审批通过后才执行，
      // 避免审批被拒时已删消息无法补回（旧实现在 _runInference 前已删除并落库）。
      // 7.5c：onApproved 在 SkillStartEvent 时回调（审批通过、executeStream 开始前）。
      await _runInference(
        token,
        lastUserContent!,
        onApproved: () {
          var removedCount = 0;
          while (_messages.isNotEmpty &&
              _messages.last.role == AssistantMessageRole.assistant) {
            final removed = _messages.removeLast();
            unawaited(_repo.deleteMessage(removed.id));
            removedCount++;
          }
          // 同步 memoryStore._recent 尾部（PRD 7.5d item 3：三源一致性）。
          _memoryStore.removeLast(removedCount);
          // 删除后刷新生成态，使界面立即反映已移除待重生成的 assistant 消息。
          state = AiGenerating(
            sessionId: _sessionId,
            messages: List.of(_messages),
            character: _currentPersona!,
          );
        },
      );
    }
  }

  /// 删除指定消息（含其后的后续消息级联）。
  Future<void> deleteMessage(String messageId) async {
    await _runSerialized(() async {
      if (_disposed) return;
      final idx = _messages.indexWhere((m) => m.id == messageId);
      if (idx == -1) return;
      final toRemove = _messages.sublist(idx);
      _messages.removeRange(idx, _messages.length);
      for (final m in toRemove) {
        await _repo.deleteMessage(m.id);
      }
      // 同步 memoryStore._recent（PRD 7.5d item 3：三源一致性）。
      _memoryStore.removeWhere((m) => toRemove.any((r) => r.id == m.id));
      if (_messages.isEmpty && _currentPersona != null) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: _currentPersona!.name,
          characterEmoji: _currentPersona!.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(_currentPersona!.name),
        );
      } else {
        state = AiReady(
          sessionId: _sessionId,
          messages: List.of(_messages),
          character: _currentPersona!,
        );
      }
      // 7.5+ 真正修复版：页面进入后异步懒加载默认 chat 模型。
      // 上一版（revert e97eb19）误用 kModelScopeModels 预置常量（无本地 filePath），
      // 导致用户自带 GGUF / 仅选中未下载时静默失败。正确路径见 [_ensureChatLoaded]。
      // 不阻塞 _seedAndInit：模型加载耗时（大模型数秒~数十秒）在后台进行，
      // 用户先看到 AiReady 可浏览历史；加载完成 isReady=true 后即可发消息。
      // sendMessage 仍保留 isReady 防御（用户极快发消息时仍走 AiError 引导）。
      unawaited(_ensureChatLoaded());
    });
  }

  /// 重试（从错误态重发最后一条 user）。
  Future<void> retry() => regenerate();

  /// 页面进入后异步懒加载默认 chat 模型（fire-and-forget，页面进入不阻塞）。
  ///
  /// 核心逻辑委托给 [_tryAutoLoadChatModel]。`unawaited` 调度后台跑，_seedAndInit
  /// 不阻塞。当前进入初始化已由 [_ensureModelReady] 同步加载（带过渡页），此方法
  /// 仅作为 sendMessage / regenerate 的兜底预加载保留。
  ///
  /// Phase 10 优化 + 决策 3：云端推理跳过本地模型装载（[._tryAutoLoadChatModel]
  /// 内置守卫），经统一语义 [isCloudRuntime] 判定（见 cloud_semantics.dart）。
  Future<void> _ensureChatLoaded() async {
    if (await isCloudRuntime(ref)) return;
    await _tryAutoLoadChatModel();
  }

  /// 进入初始化统一入口：确保推理就绪（带加载过渡页 + 按原因引导）。
  ///
  /// **业务层无感**：本地与云端统一就绪，调用方不判 isCloud / 不看返回值，
  /// 只消费 [AiChatState]——成功后由调用方进 chat 态；失败本方法已设 [AiError]
  /// （带 [AiErrorGuide] 引导去设置 / 清理运存），调用方用 `state is AiError`
  /// 判定即可中止。
  ///
  /// 流程（本地）：切 [AiModelLoading] 显示加载过渡 → [_tryAutoLoadChatModel]
  /// 自动加载默认模型 → 成功不动 state（由调用方进 chat 态）→ 失败设 [AiError]。
  /// 流程（云端）：天然就绪，直接返回（不装本地 GGUF，无加载过渡假象）。
  ///
  /// 供 [_loadSession]（进入页面同步等待模型就绪）与 sendMessage 兜底复用。
  ///
  /// Phase 10 优化 + 决策 4（2026-08-14）：云端推理（activeLlmRuntime 为
  /// AnthropicRuntime 等，isLocal=false）走网络请求，不需要本地 chat 模型——
  /// 云端直接就绪，跳过本地模型装载（消除「进入 AI 助手页仍加载本地 GGUF」假象）。
  /// 此处保留 isCloudRuntime 仅用于「本地才切 AiModelLoading 过渡」（云端不该
  /// 显示本地装载过渡），属 UI 编排而非推理来源分支。
  Future<void> _ensureModelReady() async {
    if (_modelManager.isReady) return; // 本地已就绪
    if (await isCloudRuntime(ref)) return; // 云端天然就绪
    if (!_disposed) {
      state = const AiModelLoading('正在装载模型...');
    }
    final result = await _tryAutoLoadChatModel();
    if (_disposed) return;
    if (result != LlmReadyResult.success) {
      state = _modelErrorState(result);
    }
  }

  /// 把模型加载失败结果映射为带引导的 [AiError]。
  ///
  /// 文案与 [AiErrorGuide] 按失败原因区分，供 [_ensureModelReady] 及
  /// sendMessage 兜底复用。返回的 AiError 已携带 [AiErrorGuide]，
  /// UI 据此渲染「去设置 / 清理运存」等引导按钮。
  AiError _modelErrorState(LlmReadyResult result) {
    final (message, guide) = switch (result) {
      LlmReadyResult.noDefaultModel => (
          '尚未配置默认模型。请到「设置 → 模型设置」选择并下载一个模型后重试。',
          AiErrorGuide.goToModelSetup),
      LlmReadyResult.notDownloaded => (
          '默认模型尚未下载。请到「设置 → 模型设置」下载后再试。',
          AiErrorGuide.goToModelSetup),
      LlmReadyResult.insufficientMemory => (
          '设备可用运存不足，无法加载模型。请清理后台应用或关闭部分占用后再试。',
          AiErrorGuide.freeUpMemory),
      _ => (
          '模型加载失败，请重试。',
          AiErrorGuide.none,
        ),
    };
    return AiError(
      sessionId: _sessionId,
      messages: List.of(_messages),
      errorMessage: message,
      character: _currentPersona ??
          const AssistantPersona(
            id: 'builtin_default',
            userId: '0',
            name: '小星',
            createdAt: 0,
          ),
      guide: guide,
    );
  }

  /// P0+P1 核心：尝试自动加载默认 chat 模型到 ModelManager。
  ///
  /// 返回 [ChatModelLoadResult] 区分失败原因，供调用方按场景引导：
  /// - [LlmReadyResult.noDefaultModel]：未配置默认模型 → 引导去设置；
  /// - [LlmReadyResult.notDownloaded]：已配置但未下载 → 引导去下载；
  /// - [LlmReadyResult.insufficientMemory]：运存不足 → 引导清理运存；
  /// - [LlmReadyResult.scanFailed] / [LlmReadyResult.loadError]：通用错误。
  ///
  /// 调用方：
  ///   1) [_ensureChatLoaded] 后台预加载（fire-and-forget，页面进入时跑）
  ///   2) [_ensureModelReady] 进入初始化同步加载（过渡 + 按原因引导）
  ///   3) sendMessage 早退分支（await，失败才设 AiError）
  ///
  /// 流程（P1 修 scan 时序 bug — 之前 is ModelScanIdle 触发后不重检，下次 check 时
  /// 还在 ModelScanScanning 导致静默 fail）：
  /// 1. 等 modelScanNotifier 完成：Idle 触发 scan；Scannning await notifier.future；
  ///    Done 直接用。重检保证 await 完后才进行下一步
  /// 2. 取 ModelProviderReady.defaultModelId（用户已设的默认）
  /// 3. 在 ModelScanDone.models 匹配（必须非 embedding）
  /// 4. 构造 ModelInfo(id=scanned.id) 让 storage 解析到 models/{id}.gguf（真实本地文件）
  /// 5. 经 LocalLlmResourceManager.ensureChatLoaded 加载（槽位互斥 + 幂等复用）
  Future<LlmReadyResult> _tryAutoLoadChatModel() async {
    final mgr = ref.read(modelManagerProvider);
    if (mgr.isReady) return LlmReadyResult.success;
    try {
      // 1. 等 scan 完成（Idle/Scannning/Done 三态安全处理 — P1 修复时序 bug）
      // 注意：ModelScanNotifier extends Notifier（非 AsyncNotifier），无 .future getter；
      // 用 ref.listenManual + Completer 等 state 变 ModelScanDone
      final scanNotifier = ref.read(modelScanNotifierProvider.notifier);
      final currentScan = ref.read(modelScanNotifierProvider);
      if (currentScan is! ModelScanDone) {
        if (currentScan is ModelScanScanning) {
          // 已有 scan 在跑，等它完成（避免并发 scan 重置 state）。
          // **超时兜底（根治「重试卡 AiRestoring」）**：ref.listen 默认
          // fireImmediately=false，存在竞态——listener 注册前 scan 已完成
          // （状态已变 Done）时，listener 收不到 Done，Completer 永不 complete，
          // await 永久挂起，_seedAndInit 链卡死 AiRestoring。加 5s 超时降级
          // 为 scanFailed（由上层转 AiError 暴露重试入口），杜绝无界等待。
          final c = Completer<void>();
          ref.listen<ModelScanState>(
            modelScanNotifierProvider,
            (_, next) {
              if (next is ModelScanDone && !c.isCompleted) c.complete();
            },
            fireImmediately: false,
          );
          await c.future.timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              _log.warning('_tryAutoLoadChatModel: 等待 scan 完成超时（5s），降级 scanFailed');
            },
          );
        } else {
          // ModelScanIdle（或被并发重置的中间态）→ 触发 scan
          await scanNotifier.scan();
        }
        if (ref.read(modelScanNotifierProvider) is! ModelScanDone) {
          _log.warning('_tryAutoLoadChatModel: scan 未达 Done');
          return LlmReadyResult.scanFailed;
        }
      }
      final scanState = ref.read(modelScanNotifierProvider) as ModelScanDone;

      // 2. 取默认模型 id
      final mpState = ref.read(modelProviderProvider);
      if (mpState is! ModelProviderReady || mpState.defaultModelId == null) {
        _log.warning('_tryAutoLoadChatModel: ModelProvider 未 Ready 或无默认');
        return LlmReadyResult.noDefaultModel;
      }
      final defaultId = mpState.defaultModelId!;

      // 3. 匹配 ScannedModel（必须非 embedding）
      ScannedModel? match;
      for (final s in scanState.models) {
        if (s.id == defaultId && !s.isEmbedding) {
          match = s;
          break;
        }
      }
      if (match == null) {
        _log.warning(
          '_tryAutoLoadChatModel: 默认模型 $defaultId 未在扫描结果中找到'
          '（可能未下载；请到「设置 → 模型设置」下载）',
        );
        return LlmReadyResult.notDownloaded;
      }

      // 4. 构造 ModelInfo（id = scanned.id，让 storage 解析到 models/{id}.gguf）
      final model = ModelInfo(
        id: match.id,
        name: match.fileName.replaceAll('.gguf', ''),
        sizeBytes: match.sizeBytes,
        quant: match.quant ?? 'unknown',
        url: '',
        isEmbedding: false,
      );
      _log.info('懒加载 chat 模型: id=${model.id} file=${match.fileName}');
      await ref.read(localLlmResourceManagerProvider).ensureChatLoaded(model);
      if (_modelManager.isReady) {
        // 修复「local 模式发消息不推理」：记录 chatModel 并重建 AgentHub，
        // 使 SkillContext.ensureReady 拿到非空 chatModel（懒装载晚于 hub 首建）。
        _chatModel = model;
        _rebuildAgentHub();
        return LlmReadyResult.success;
      }
      return LlmReadyResult.loadError;
    } catch (e, st) {
      // 区分运存不足（ModelManager.load 预检拒绝，抛 ModelLoadException 含"内存不足"）
      // 与其他加载错误，给不同引导。
      if (e is ModelLoadException && e.message.contains('内存不足')) {
        _log.warning('_tryAutoLoadChatModel: 运存不足: $e');
        return LlmReadyResult.insufficientMemory;
      }
      _log.warning('_tryAutoLoadChatModel failed: $e\n$st');
      return LlmReadyResult.loadError;
    }
  }

  // --- 内部推理流程（7.5c：经 AgentHub 编排） ---

  /// 7.5c：经 [AgentHub.run] 消费 [AgentEvent] 流。
  ///
  /// 审批/Tracer/取消经 Executor 统一拦截（D-01/D-06/D-10），Notifier 不再
  /// 直调 [ModelManager.generateStream]（AC1）或手动调 [ApprovalManager.request]。
  ///
  /// [onApproved] 在 [SkillStartEvent] 时回调（审批已通过、executeStream 即将
  /// 开始）。语义等价于旧"审批后、buildRequest 前"（风险 2：删旧 assistant 时机正确）。
  Future<void> _runInference(
    int token,
    String userQuery, {
    void Function()? onApproved,
  }) async {
    if (_disposed || _currentPersona == null) return;

    // 统一就绪（决策 4）：经 [_ensureModelReady] 确保推理就绪——本地未就绪时
    // 自动加载（失败设 AiError），云端天然就绪。业务层无感：不判 isCloud / 不看
    // 返回值，只消费 state——失败时 [_ensureModelReady] 已设 AiError，用
    // `state is AiError` 判定中止。
    // 7.5+ 防御（仅本地）：模型未就绪时直接设 AiError，避免
    // AssistantChatSkill.executeStream -> generateStream 在 channel 未加载时 hang
    // （llamadart 内部不抛异常也不 done，listen 永远 pending，导致 regenerate 后
    // state 永远卡在 AiGenerating 的 loading spinner）。sendMessage 已有同款前置检查；
    // regenerate 走 _runInference 必须同样防御。决策 3 补漏：云端推理不依赖本地
    // 模型就绪（isReady 恒 false），跳过本地模型未加载防御（云端走网络请求）——
    // 原过渡方案只覆盖 sendMessage/_ensureModelReady/_ensureChatLoaded，
    // _runInference（regenerate 等公共入口）漏加守卫导致 always cloud 下发消息
    // 误报「模型未加载」。
    await _ensureModelReady();
    if (_disposed || state is AiError) return;

    // 构造真实取消令牌（D-10：替代 noop）
    _cancelToken = _RealCancellationToken();

    // 构造 AgentInput（D-01：AgentHub 唯一入口）
    final input = AgentInput(
      intent: 'assistant_chat',
      params: {
        'personaId': _currentPersona!.id,
        'query': userQuery,
        'sessionId': _sessionId,
      },
      userMessage: userQuery,
    );

    // 取消上一轮可能仍在进行的流式订阅（WR-03：避免旧订阅泄漏）
    await _currentSubscription?.cancel();
    _currentSubscription = null;

    final full = StringBuffer();

    // A 方案根治：runtime 未就绪时 _agentHub 可能为 null（_buildAgentHub 非阻塞
    // 降级）。此时**有限等待 runtime 就绪**（带超时，避免重演永久挂起）后重建
    // hub 再推理；超时仍无 runtime 才报 AiError。不能立即报错——async
    // activeLlmRuntimeProvider（测试 override / 生产真实解析）首次 resolve 需要
    // 时间，_seedAndInit 早期 _rebuildAgentHub 时 .value 尚为 null，用户/测试
    // 紧接着 sendMessage 会误报「推理引擎未就绪」（0809e9f 引入的回归）。
    var agentHub = _agentHub;
    if (agentHub == null) {
      try {
        await ref
            .read(activeLlmRuntimeProvider.future)
            .timeout(const Duration(seconds: 10));
      } catch (_) {
        // 超时/解析失败 → runtime 不可用，报错（有限等待已尽力，不无限阻塞）。
      }
      if (_disposed) return;
      _rebuildAgentHub();
      agentHub = _agentHub;
      if (agentHub == null) {
        await _handleError(
          StateError('AI 推理引擎未就绪，请稍后重试'),
        );
        return;
      }
    }

    _currentSubscription = agentHub.run(input, cancel: _cancelToken).listen(
      (event) async {
        if (_disposed || token != _idToken) return;
        switch (event) {
          case TokenEvent(:final chunk):
            full.write(chunk);
            ref.read(aiAssistantPartialTextProvider.notifier).state =
                full.toString();
          case SkillStartEvent():
            // 审批已通过、executeStream 即将开始 -> 回调删旧 assistant（风险 2）
            onApproved?.call();
          case SkillResultEvent(:final result):
            if (result.isSuccess) {
              final reply =
                  (result as SkillSuccess).value['reply'] as String? ??
                      full.toString();
              await _finalizeAssistant(token, reply);
            } else {
              // 审批拒绝或 Skill 失败 -> 回到就绪态，不残留 partialText
              ref.read(aiAssistantPartialTextProvider.notifier).state = '';
              state = AiReady(
                sessionId: _sessionId,
                messages: List.of(_messages),
                character: _currentPersona!,
              );
            }
          case DoneEvent():
            // 压缩延迟触发在 7.5e 实现；此处保持 unawaited(_maybeCompress())
            if (full.isEmpty && !_disposed) {
              ref.read(aiAssistantPartialTextProvider.notifier).state = '';
            }
          case ErrorEvent(:final error, :final cause):
            await _handleError(cause ?? Exception(error));
          case ThinkingEvent():
            break;
          case MessageEvent():
            break;
        }
      },
      onError: (e) async {
        if (_disposed || token != _idToken) return;
        // D-10：stopGeneration 导致的取消不是错误，回 AiReady（不残留 partialText）。
        // _RealCancellationToken.cancel() -> Executor throwIfCanceled 抛 StateError，
        // 此处识别 isCanceled 标志区分"用户主动取消"与"真实异常"。
        if (_cancelToken?.isCanceled ?? false) {
          ref.read(aiAssistantPartialTextProvider.notifier).state = '';
          state = AiReady(
            sessionId: _sessionId,
            messages: List.of(_messages),
            character: _currentPersona!,
          );
          return;
        }
        await _handleError(e);
      },
      cancelOnError: true,
    );
  }

  Future<void> _finalizeAssistant(int token, String rawFull) async {
    if (_disposed || token != _idToken) return;

    // MCP 对齐（2026-08-11）：legacy 工具标记回填（runTools）已删，工具调用
    // 由 ReAct 循环（processMessageStream）处理，最终内容即模型原始输出。
    final finalContent = rawFull;

    final assistantMsg = AssistantSessionMessage(
      id: const Uuid().v4(),
      userId: _repo.userId,
      sessionId: _sessionId,
      role: AssistantMessageRole.assistant,
      content: finalContent,
      tokenCount: estimateTokens(finalContent),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    await _runSerialized(() async {
      if (_disposed) return;
      await _service.recordAssistantMessage(
        message: assistantMsg,
        // MCP 对齐：legacy 工具标记回填已删，ReAct 最终内容即模型原始输出。
        toolEnriched: null,
      );
      _messages.add(assistantMsg);
      state = AiReady(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
    });

    ref.read(aiAssistantPartialTextProvider.notifier).state = '';

    // 3. 异步压缩检测（D-11：3s debounce，避免占用主推理队列）
    _scheduleCompress();
  }

  Future<void> _handleError(Object e) async {
    if (_disposed) return;
    ref.read(aiAssistantPartialTextProvider.notifier).state = '';
    state = AiError(
      sessionId: _sessionId,
      messages: List.of(_messages),
      errorMessage: e.toString(),
      character: _currentPersona!,
    );
  }

  /// 调度压缩检测（D-11：3s debounce）。
  ///
  /// 用 Timer 延迟 3 秒触发 [_maybeCompress]，3 秒内多次调用只执行最后一次。
  /// 这样压缩不直接占用 [_runSerialized] 串行队列，避免在用户快速连续发消息时
  /// 阻塞推理。Timer 在 [dispose] 时被取消（防止泄漏）。
  void _scheduleCompress() {
    _compressTimer?.cancel();
    _compressTimer = Timer(const Duration(seconds: 3), () {
      if (_disposed) return;
      unawaited(_maybeCompress());
    });
  }

  /// 历史压缩（[ContextCompressor] 基于 AssistantSessionMessage）。
  Future<void> _maybeCompress() async {
    if (_disposed || _currentPersona == null) return;
    await _runSerialized(() async {
      if (_disposed) return;
      final systemTokens = estimateTokens(_currentPersona!.systemPrompt);
      final compressed = await _compressor.compressIfNeeded(
        messages: List.of(_messages),
        maxTokens: _currentPersona!.maxTokens,
        systemPromptTokens: systemTokens,
        personaId: _currentPersona!.id,
      );
      if (compressed != _messages) {
        _messages
          ..clear()
          ..addAll(compressed);
        await _repo.saveAll(_sessionId, compressed);
        // 2026-08-15：压缩后同步内存 Store 的最近窗口，使 ReAct 历史注入
        // （processMessageStream 读 memoryStore.recent）读到压缩后历史（摘要 +
        // 最近几条），否则会继续注入压缩前的原始全量历史（信息重复 + token 超
        // 预算，撑爆上下文）。
        _service.memoryStore.replaceRecent(compressed);
        state = AiReady(
          sessionId: _sessionId,
          messages: List.of(_messages),
          character: _currentPersona!,
        );
      }
    });
  }

  // --- 工具方法（保留） ---

  /// 根据角色名返回推荐问题。
  List<String> suggestedQuestionsFor(String characterName) {
    return _suggestedQuestions[characterName] ?? _suggestedQuestions['default']!;
  }

  static const Map<String, List<String>> _suggestedQuestions = {
    'default': [
      '你好，介绍一下你自己',
      '你能帮我做什么？',
      '讲一个有趣的故事',
    ],
    '小星': [
      '今天天气怎么样？',
      '帮我查一下最新的科技新闻',
      '用一句话解释量子计算',
    ],
    '小月': [
      '推荐一本值得读的书',
      '如何保持每天的好心情？',
      '给我一些放松的建议',
    ],
    '阿杰': [
      '帮我写一段产品文案',
      '这个点子怎么样？',
      '给我一些创意灵感',
    ],
  };

  /// 解析当前聊天模型信息（用于 UI 展示）。
  Future<Map<String, dynamic>> resolveChatModelInfo() async {
    final id = _modelManager.loadedModelId;
    if (id == null) return {'name': '未加载', 'size': 0, 'params': ''};
    final info = modelInfoById(id);
    return {
      'name': info.name,
      'size': info.sizeBytes,
      'params': info.quant,
    };
  }
}

/// 真实取消令牌（D-10：替代 CancellationToken.noop）。
///
/// [stopGeneration] 调 [cancel] 后，经 Executor/Skill 内 [throwIfCanceled] 传播
/// 中断 generateStream 流。实例私有，仅 Notifier 的 stopGeneration 可 cancel。
class _RealCancellationToken implements CancellationToken {
  bool _canceled = false;

  void cancel() => _canceled = true;

  @override
  bool get isCanceled => _canceled;

  @override
  void throwIfCanceled() {
    if (_canceled) {
      throw StateError('推理已取消');
    }
  }
}
