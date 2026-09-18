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
    show
        modelManagerProvider,
        activeLlmRuntimeProvider,
        localLlmResourceManagerProvider,
        cloudConfigMissingReason;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/context_window_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart'
    show TopNotification, globalNavigatorKeyProvider;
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
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider;
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/assistant_model_loader.dart'
    show AssistantModelLoader, LlmReadyResult;
import 'package:nebula_flutter/features/ai_assistant/skill/assistant_chat_skill.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/context_compressor.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/input_sanitizer.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_tracer_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/model_readiness.dart';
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
  late   AgentTracer _tracer;
  AgentHub? _agentHub;

  /// 组合根注册后的 SkillRegistry（提升存储）：装载 chat 模型后
  /// [_rebuildAgentHub] 需复用同一 registry 重建 hub。
  SkillRegistry? _skillRegistry;

  /// 最近成功装载的 chat 模型：注入 [AgentHub] -> SkillContext.ensureReady，
  /// 供 local runtime（LlamadartRuntime）按需装载/幂等复用。
  /// null 时 local runtime 依赖「chat 槽已就绪」幂等短路（B 兜底）。
  ModelInfo? _chatModel;

  /// 本地 chat 模型装载器（拆出自本 Notifier，纯装载逻辑，架构优化）。
  late AssistantModelLoader _modelLoader;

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

  /// 恢复对话看门狗（2026-09-01）：build 后 15s 内仍未离开 [AiRestoring] 即强制
  /// 转 [AiError] 并暴露卡住步骤——「正在恢复对话…」不再无限死转（此前多轮修改
  /// 未根治的真机卡死：任何一步 DB await 挂起即永久 AiRestoring，UI 无重试入口）。
  Timer? _restoreWatchdog;

  /// 恢复已被看门狗中止：_seedAndInit 晚到的终态不得覆盖看门狗设的 AiError。
  bool _restoreAborted = false;

  /// 重新生成（regenerate）待删旧回复标记（2026-09-01 UX 修订）：WR-06 原在
  /// 审批通过（SkillStartEvent）即删除末尾 assistant——本地 eval + 撞锁重试
  /// 可达数秒，期间旧气泡消失只剩空白占位（用户反馈「点重新推理气泡消失数秒」）。
  /// 改为**推迟到首块 token 到达才删**：暖机期旧回复保持可见，首块到达时新流
  /// 已顶上；审批被拒/生成失败时旧回复完整保留（比旧行为更稳）。
  bool _pendingRegenerateDelete = false;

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
    _contextBuilder = const LlmContextBuilder();
    _tracer = ref.watch(aiAssistantTracerProvider);
    // 声明式订阅本地资源管理器：让其在 notifier 首次构建（build 帧内）就绪。
    // 若不声明依赖，_buildAgentHub 会在 activeLlmRuntimeProvider resolve 的
    // `ref.listen` 回调里**首次** `ref.read` 它（含 OOM 监控副作用）→ 首建 setValue
    // 传播 → UncontrolledProviderScope 在 build 期被 markNeedsBuild → 抛
    // 「setState during build」（实测：always cloud 必现）。ref.watch 建立真实依赖，
    // 首建发生在 build 帧内且无 watcher 竞态，listen 回调再 read 不再首建。
    ref.watch(localLlmResourceManagerProvider);

    // 人格变更就地应用:AI 助手已是常驻底部 tab，notifier 常驻存活——
    // switchPersona 只写 SP + invalidate currentPersonaProvider，本监听把新人格
    // 就地写入 state，避免 invalidate notifier 触发 build() 重跑 + 历史重载
    // （本地 DB 重读 / 恢复态闪烁）。notifier 未创建时无需处理，下次 build 会从
    // SP 读取最新人格（原路径不变）。
    ref.listen(currentPersonaProvider, (_, next) {
      final persona = next.value;
      if (persona != null) _applyPersonaInPlace(persona);
    });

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
    _startRestoreWatchdog();

    ref.onDispose(() {
      _disposed = true;
      _currentSubscription?.cancel();
      _compressTimer?.cancel();
      _restoreWatchdog?.cancel();
    });

    return const AiRestoring();
  }

  /// 启动恢复看门狗：15s 未离开 AiRestoring → 强制 AiError（含卡住步骤诊断）。
  ///
  /// 终态（AiWelcome/AiReady/AiError）由 [_seedAndInit] 取消本定时器；dispose
  /// 亦取消。设计为「有限等待 + 可诊断」，杜绝无限死转。
  void _startRestoreWatchdog() {
    _restoreWatchdog?.cancel();
    _restoreWatchdog = Timer(const Duration(seconds: 15), () {
      if (_disposed || !ref.mounted) return;
      if (state is AiRestoring) {
        _restoreAborted = true;
        final step = (state as AiRestoring).step;
        _log.error('恢复对话超时（15s），卡在步骤 $step，强制转 AiError');
        state = AiError(
          sessionId: _sessionId,
          messages: List.of(_messages),
          errorMessage: '恢复对话超时（卡在「${_stepLabel(step)}」），请重试',
          character: _currentPersona ?? _fallbackPersona,
        );
      }
    });
  }

  /// 恢复步骤的中文标签（watchdog 诊断文案用）。
  static String _stepLabel(AiRestoreStep step) => switch (step) {
        AiRestoreStep.seedPersonas => '播种内置人格',
        AiRestoreStep.prepareSession => '准备会话',
        AiRestoreStep.loadHistory => '加载历史消息',
      };

  /// 看门狗兜底人格（避免 AiError 构造引用未初始化的 _currentPersona）。
  AssistantPersona get _fallbackPersona => const AssistantPersona(
        id: 'builtin_default',
        userId: '0',
        name: '小星',
        createdAt: 0,
      );

  /// 推进恢复阶段（UI 可见的「正在恢复对话…（加载历史）」）。
  void _setRestoreStep(AiRestoreStep step, [String? detail]) {
    if (_disposed) return;
    state = AiRestoring(step: step, detail: detail);
  }

  Future<void> _seedAndInit() async {
    if (_disposed) {
      if (!_seedCompleter.isCompleted) _seedCompleter.complete();
      return;
    }
    _log.info('_seedAndInit start userId=${_repo.userId}');
    try {
      // 初始 build state 即 AiRestoring(step: seedPersonas)，无需同步再设
      // （build 期改 state 会被 Riverpod 拒绝）；首个 await 之后的阶段推进
      // 均为异步帧内，安全。
      //
      // 2026-09-01「恢复卡死根治」：播种是 **best-effort 维护操作**（内置人格
      // 旧数据亦可正常合并展示），挂起 5s 即跳过继续恢复——不再允许单次维护
      // 操作把恢复流程无限卡在「播种内置人格」（用户实测必现）。后续 DB 步骤
      // 同样有界等待（见下），恢复链路整体永不无限挂起。
      try {
        await _repo
            .seedBuiltinPersonas()
            .timeout(const Duration(seconds: 5));
      } on TimeoutException {
        _log.warning('seedBuiltinPersonas 超时（5s），跳过播种继续恢复');
      }
      if (!ref.mounted) return; // provider 被 invalidate/rebuild 时旧 ref 已失效
      _log.info('seedBuiltinPersonas done');
      _setRestoreStep(AiRestoreStep.prepareSession);
      try {
        _sessionId = await _repo
            .ensureDefaultSession()
            .timeout(const Duration(seconds: 10));
      } on TimeoutException {
        // 默认会话挂起：降级空会话继续（历史为空），不再无限卡恢复。
        _log.warning('ensureDefaultSession 超时（10s），降级空会话继续');
        _sessionId = '';
      }
      if (!ref.mounted) return;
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
        memoryStore: _memoryStore,
        contextWindowManager: _contextWindow,
        contextBuilder: _contextBuilder,
        retriever: _ragRetriever,
        // AI-SPEC §7 可观测性：注入 ReAct 链路 tracer（react.turn/tool_call 采集）
        tracer: _tracer,
        reactToolProviderGetter: () => ref.read(nebulaToolProviderProvider),
        reactRegistryGetter: () => ref.read(nebulaServiceRegistryProvider),
        reactSelectorGetter: () => ref.read(toolSelectorProvider),
        reactRuntimeLoader: () => ref.read(activeLlmRuntimeProvider.future),
        reactAdapterLoader: () => ref.read(llmToolAdapterProvider.future),
      );
      _modelLoader = AssistantModelLoader(
        ref: ref,
        onChatModelLoaded: (model) {
          // 修复「local 模式发消息不推理」：记录 chatModel 并重建 AgentHub，
          // 使 SkillContext.ensureReady 拿到非空 chatModel（懒装载晚于 hub 首建）。
          _chatModel = model;
          _rebuildAgentHub();
        },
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
      ref.listen(activeLlmRuntimeProvider, (prev, _) {
        // runtime 变更（策略/默认 Provider 切换）时重建 AgentHub。
        //
        // 时序加固（2026-09-01）：
        // ① 推迟到微任务——cloud 首次 resolve 可能恰逢页面 build 期，同步
        //    _rebuildAgentHub read 首建会「setState during build」。
        // ② 仅在「有进行中推理」时中断老 generation——切 runtime 时老 llama.cpp
        //    若未中断，新 generate 撞同一 context 报「already in progress」。
        //    **无生成时不触碰 state / _idToken**：正常重启进入页面时 runtime
        //    也可能变化（local 装载 / cloud resolve），若无条件 `state = AiReady`
        //    + `_idToken++` 会覆盖 _loadSession 加载中的历史状态（实测：重启进入
        //    后历史记录不显示）。无生成时仅重建 AgentHub，加载流程不受干扰。
        scheduleMicrotask(() {
          // ref.mounted 覆盖「provider invalidate/rebuild 后旧 ref 失效」——
          // _disposed 只挡 dispose（onDispose 时序依赖），rebuild 场景旧 ref
          // 已弃用但 _disposed 可能仍 false，用 ref.mounted 一并拦截。
          if (!ref.mounted || _disposed) return;
          final hadActiveGeneration = _currentSubscription != null;
          if (hadActiveGeneration) {
            _currentSubscription?.cancel();
            _currentSubscription = null;
            _cancelToken?.cancel();
            _cancelToken = null;
            _idToken++;
            prev?.value?.cancel();
            ref.read(aiAssistantPartialTextProvider.notifier).state = '';
            if (state is AiGenerating && _currentPersona != null) {
              state = AiReady(
                sessionId: _sessionId,
                messages: List.of(_messages),
                character: _currentPersona!,
              );
            }
          }
          _rebuildAgentHub();
        });
      });
      _rebuildAgentHub();

      // 当前人格：SP 持久化（key 切换为 persona id），默认取内置 default
      final prefs = ref.read(sharedPreferencesProvider);
      final savedPersonaId = prefs.getString('ai_assistant_current_persona');
      List<AssistantPersona> personas;
      try {
        personas = await _repo
            .loadPersonas()
            .timeout(const Duration(seconds: 10));
      } on TimeoutException {
        // 人格加载挂起：降级为可见错误（带重试），不再无限卡恢复。
        _log.warning('loadPersonas 超时（10s），转人格加载失败');
        personas = const <AssistantPersona>[];
      }
      if (!ref.mounted) return; // provider 重建后旧 ref 失效，停止继续用 ref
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

      // 看门狗已把卡死转 AiError：不再继续加载历史（避免晚到终态覆盖诊断）。
      if (_restoreAborted || !ref.mounted) {
        // 诊断：静默早退是「卡在播种内置人格」的头号嫌疑（ref.mounted 被
        // 外部失效置 false 时无任何日志）。此分支必须打点。
        _log.warning(
          'restore 提前退出: restoreAborted=$_restoreAborted '
          'refMounted=${ref.mounted}',
        );
        return;
      }
      _log.info('restore: 设置 loadHistory 步骤前');
      _setRestoreStep(AiRestoreStep.loadHistory);
      _log.info('restore: loadHistory 步骤已设置，进入 _loadSession');
      await _loadSession();
    } catch (e, st) {
      // 关键修复：原 try 无 catch，异常导致 try 中断 + finally complete ready，
      // 但 state 永远停留在 AiRestoring（"正在恢复对话"卡死，UI 一直转），
      // 用户无法恢复（onRetry 只在 AiError 显示，AiRestoring 无入口）。
      // 改为：异常时设 AiError 暴露给用户，让 onRetry 可用 + 排查具体原因。
      // _runSerialized 内的 unawaited(_ensureChatLoaded) 自身有 try-catch 不会冒到此处；
      // 抛出源通常是 _repo DAO（loadPersonas/loadMessages/ensureDefaultSession）。
      _log.error('_seedAndInit failed: $e\n$st');
      if (!_disposed && !_restoreAborted) {
        state = AiError(
          // catch 分支不依赖 _sessionId（异常可能在线 201 赋值前触发，
          // 引用未初始化字段会 LateInitializationError 二次冒泡，再被外层吞，
          // 回到 state 永远 AiRestoring 的死循环）。用空串兜底：AiError 不按
          // sessionId 业务路由，仅展示给用户用于排查。
          sessionId: '',
          messages: const [],
          errorMessage: 'AI 助手初始化失败：$e',
          character: _fallbackPersona,
        );
      }
    } finally {
      _restoreWatchdog?.cancel();
      _restoreWatchdog = null;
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
    if (!ref.mounted || _disposed || _currentPersona == null) return;

    // 模型就绪独立异步（更新 modelReadyProvider），**不阻塞历史加载**——根治
    // 「模型加载失败/挂起整页卡 AiRestoring 或整页 AiError」（历史与模型解耦）：
    // 历史消息加载完即 AiReady/AiWelcome，模型就绪与否只影响人格入口显隐与
    // 发消息前置检查。
    // 诊断边界日志（2026-09-01 黑盒定位）：loadPersonas 之后若无本行即卡在
    // _loadSession 入口（_ensureModelReady 调度或 state 更新同步段）。
    _log.info('_loadSession start sessionId=$_sessionId');
    unawaited(_ensureModelReady());

    List<AssistantSessionMessage> history;
    try {
      history = await _repo
          .loadMessages(_sessionId)
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      // 历史加载挂起：降级空历史（进欢迎页），不再无限卡「加载历史消息」。
      _log.warning('loadMessages 超时（10s），降级空历史继续');
      history = const <AssistantSessionMessage>[];
    }
    _log.info('loadMessages done: ${history.length} 条');

    if (!ref.mounted || _disposed) return;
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

    // 统一就绪门控（sendMessage / regenerate 共用，见 [_ensureReadyOrNotify] doc）：
    // 经 _ensureModelReady 自动装载默认模型 / 云端校验配置（in-flight 合并防重入），
    // 未就绪按原因提示引导并中止——解决"页面进入立即发消息 vs 后台预加载"的竞争。
    if (!await _ensureReadyOrNotify()) return;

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

  /// 就地应用新人格（不重跑 [build]、不重载历史）。
  ///
  /// 由 `ref.listen(currentPersonaProvider)` 驱动（见 [build]）：角色面板
  /// `switchPersona` 只写 SP + invalidate `currentPersonaProvider`，本方法把
  /// 结果就地写入 state。语义与 [selectCharacter] 一致（保留会话与消息，
  /// 仅换 character / 欢迎态文案），但**不**重读人格表、**不**写 SP——
  /// 那是调用方（面板）的职责。
  ///
  /// 同 id 直接返回：`currentPersonaProvider` 失效或人格表刷新会重复派发，
  /// 避免无谓重建。
  void _applyPersonaInPlace(AssistantPersona persona) {
    if (_currentPersona?.id == persona.id) return;
    _currentPersona = persona;
    state = applyPersonaToState(state, persona);
  }

  /// 就地把人格应用到 [state]（纯函数，覆盖各状态分支，便于单测）。
  ///
  /// - 有 character 的状态（Ready/Generating/Error）：换 character，**保留**
  ///   sessionId 与 messages（会话跨角色共享）；
  /// - 欢迎态：人物文案与推荐问题随人格更新（与 [selectCharacter] 同款）；
  /// - 无 character 的状态（Restoring/ModelLoading）：原样返回，恢复完成后
  ///   由后续流程读取 `_currentPersona`。
  @visibleForTesting
  static AiChatState applyPersonaToState(
    AiChatState state,
    AssistantPersona persona,
  ) =>
      switch (state) {
        AiReady(:final sessionId, :final messages) => AiReady(
            sessionId: sessionId,
            messages: messages,
            character: persona,
          ),
        AiGenerating(:final sessionId, :final messages) => AiGenerating(
            sessionId: sessionId,
            messages: messages,
            character: persona,
          ),
        AiError(
          :final sessionId,
          :final messages,
          :final errorMessage,
          :final guide
        ) =>
          AiError(
            sessionId: sessionId,
            messages: messages,
            errorMessage: errorMessage,
            character: persona,
            guide: guide,
          ),
        AiWelcome(:final sessionId) => AiWelcome(
            sessionId: sessionId,
            characterName: persona.name,
            characterEmoji: persona.avatarEmoji,
            suggestedQuestions: suggestedQuestionsFor(persona.name),
          ),
        _ => state,
      };

  /// 切换当前人格（持久化到 SP）。
  Future<void> selectCharacter(String personaId) async {
    await _runSerialized(() async {
      if (!ref.mounted || _disposed) return;
      final personas = await _repo.loadPersonas();
      if (!ref.mounted) return; // provider rebuild 后旧 ref 失效，停止
      final target = personas.where((p) => p.id == personaId).firstOrNull;
      if (target == null) return;
      _currentPersona = target;

      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString('ai_assistant_current_persona', personaId);
      if (!ref.mounted) return; // await 后仍须检查（state setter 依赖有效 ref）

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
    // 就绪门控（2026-09-02，与 sendMessage 共用 [_ensureReadyOrNotify]）：修复前
    // regenerate 跳过门控直接置 [AiGenerating]——任何模式均未配置 LLM（本地无
    // 默认/未下载、云端无 Provider）时点「重新生成」显示推理中却无可用端点
    // （假推理）。未就绪按原因提示引导并中止，不删旧回复、不动会话态。
    if (!await _ensureReadyOrNotify()) return;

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
      // WR-06 修订（2026-09-01）：删除末尾 assistant 的副作用**推迟到首块
      // token 到达**（原在审批通过即删，暖机期气泡空白数秒）。审批被拒/生成
      // 失败时旧回复保留（比旧行为更稳，无「已删无法补回」问题）。
      await _runInference(
        token,
        lastUserContent!,
        onApproved: () {
          _pendingRegenerateDelete = true;
        },
      );
    }
  }

  /// 首块 token 到达时执行的重生成删除（见 [_pendingRegenerateDelete]）：
  /// 删除末尾连续 assistant 消息并刷新生成态——此时新流已开始，旧回复被
  /// 新内容自然替代，不再有「气泡消失数秒」的空窗。
  void _applyRegenerateDelete() {
    var removedCount = 0;
    while (_messages.isNotEmpty &&
        _messages.last.role == AssistantMessageRole.assistant) {
      final removed = _messages.removeLast();
      unawaited(_repo.deleteMessage(removed.id));
      removedCount++;
    }
    if (removedCount == 0 || _disposed) return;
    // 同步 memoryStore._recent 尾部（PRD 7.5d item 3：三源一致性）。
    _memoryStore.removeLast(removedCount);
    state = AiGenerating(
      sessionId: _sessionId,
      messages: List.of(_messages),
      character: _currentPersona!,
    );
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
  /// 委托 [_modelLoader.ensureChatLoaded]（云端跳过装载守卫内置）。`unawaited`
  /// 调度后台跑，_seedAndInit 不阻塞。当前进入初始化已由 [_ensureModelReady]
  /// 同步加载（带过渡页），此方法仅作为 sendMessage / regenerate 的兜底预加载保留。
  Future<void> _ensureChatLoaded() => _modelLoader.ensureChatLoaded();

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
  /// 统一就绪门控（**用户交互入口共用**：sendMessage / regenerate）。
  ///
  /// 经 [_ensureModelReady] 确保推理就绪（in-flight 合并防重入）：
  /// - 本地未就绪 → 自动装载默认模型（切过渡），失败按原因设 [ModelReadyError]；
  /// - 云端 → 校验 Provider/key/endpoint（未配置设错误引导），就绪天然放行。
  ///
  /// 返回是否放行生成：
  /// - 就绪（[ModelReadyOk]）→ true，调用方继续进入生成流程；
  /// - 未就绪（[ModelReadyError] / 仍在加载）→ 按原因 [TopNotification] 提示
  ///   引导并返回 false（**不设整页 AiError**，历史照常显示），调用方中止。
  ///
  /// [_runInference] 内部的静默守卫（无提示、直接 return）是另一层防御兜底，
  /// 不走本方法——本方法面向可直接提示用户的交互入口。
  Future<bool> _ensureReadyOrNotify() async {
    await _ensureModelReady();
    if (!ref.mounted) return false;
    final ready = ref.read(modelReadyProvider);
    if (ready is ModelReadyOk) return true;
    final msg = ready is ModelReadyError
        ? ready.message
        : '模型尚未就绪，请稍候再试';
    TopNotification.showError(msg);
    return false;
  }

  /// 进行中的模型就绪检查（防重入：_loadSession unawaited 与 sendMessage
  /// await 可能并发触发，共享同一 future 避免重复装载 llama.cpp）。
  Future<void>? _modelReadyInFlight;

  Future<void> _ensureModelReady() {
    return _modelReadyInFlight ??=
        _doEnsureModelReady().whenComplete(() => _modelReadyInFlight = null);
  }

  Future<void> _doEnsureModelReady() async {
    if (!ref.mounted) return; // provider 已 rebuild，旧 ref 失效（勿再 read）
    final ready = ref.read(modelReadyProvider.notifier);
    // 诊断边界日志：卡在本地装载的哪一步一目了然。
    _log.info('_ensureModelReady: isReady=${_modelManager.isReady}');
    if (_modelManager.isReady) {
      ready.setOk(); // 本地已就绪
      _log.info('_ensureModelReady done: 本地已就绪');
      return;
    }
    if (await isCloudRuntime(ref)) {
      if (!ref.mounted) return;
      // 云端可用性经统一判定 [cloudConfigMissingReason]（runtime 真实实现决定
      // 原因）：占位（未配置 Provider）/ noApiKey / invalidEndpoint → 引导去
      // 「设置 → AI 服务」配置，替代「云端天然就绪」放行后撞占位「未实现」。
      final missingReason = await cloudConfigMissingReason(ref);
      if (!ref.mounted) return;
      if (missingReason != null) {
        ready.setError(
          '尚未配置云端 AI 服务。请到「设置 → AI 服务」添加并启用一个服务商后重试。',
          AiErrorGuide.goToAiProviders,
        );
        _log.info('_ensureModelReady done: 云端 runtime 不可用: $missingReason');
        return;
      }
      ready.setOk(); // 云端可用，天然就绪（不装本地 GGUF）
      _log.info('_ensureModelReady done: 云端就绪');
      return;
    }
    ready.setLoading();
    final result = await _modelLoader.tryAutoLoadChatModel();
    if (!ref.mounted) return;
    if (result == LlmReadyResult.success) {
      ready.setOk();
    } else {
      final (message, guide) = _modelErrorInfo(result);
      ready.setError(message, guide);
    }
    _log.info('_ensureModelReady done: result=$result');
  }

  /// 重新触发模型就绪检查（ModelReadyBanner「重试」入口）。
  ///
  /// 防重入由 [_ensureModelReady] 的 in-flight 合并保证：已有检查在跑时复用
  /// 同一 future，不重复装载 llama.cpp。
  Future<void> retryModelReady() => _ensureModelReady();

  /// 把模型加载失败结果映射为（文案, 引导）元组。
  ///
  /// 文案与 [AiErrorGuide] 按失败原因区分，供 [_ensureModelReady] 更新
  /// [modelReadyProvider] 与 sendMessage 提示复用。UI 据此渲染
  /// 「去设置 / 清理运存」等引导。
  (String, AiErrorGuide) _modelErrorInfo(LlmReadyResult result) {
    return switch (result) {
      LlmReadyResult.noDefaultModel => (
          '尚未配置默认模型。请到「设置 → 模型设置」选择并下载一个模型后重试。',
          AiErrorGuide.goToModelSetup),
      LlmReadyResult.notDownloaded => (
          '默认模型尚未下载。请到「设置 → 模型设置」下载后再试。',
          AiErrorGuide.goToModelSetup),
      LlmReadyResult.insufficientMemory => (
          '设备可用运存不足，无法加载模型。请清理后台应用或关闭部分占用后再试。',
          AiErrorGuide.freeUpMemory),
      LlmReadyResult.verifyFailed => (
          '模型文件完整性校验失败（可能已被篡改），请到「设置 → 模型设置」删除后重新下载。',
          AiErrorGuide.goToModelSetup),
      _ => (
          '模型加载失败，请重试。',
          AiErrorGuide.none,
        ),
    };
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
    if (!ref.mounted || _disposed || _currentPersona == null) return;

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
    if (!ref.mounted) return;
    if (ref.read(modelReadyProvider) is! ModelReadyOk) return; // 模型未就绪，静默中止

    // 先停旧 generation（CR-04 补漏，2026-09-01）：regenerate 连点/生成中重发
    // 时，旧 llama.cpp native generation 若未中断，新 generate 会撞同一 context
    // 报「Generation failed (Bad state: llama.cpp generation is already in
    // progress)」。此处停 AgentHub 层（旧 cancelToken + 旧订阅）；**native 层
    // 的抢占由 LlamadartRuntime.generate 内部完成**（启动前 await 旧 _sub.cancel()
    // 等引擎释放 context）——不在 notifier 调 void 的 runtime.cancel()（会置
    // _sub = null，破坏 generate 的抢占等待）。
    _cancelToken?.cancel();
    _cancelToken = null;
    await _currentSubscription?.cancel();
    _currentSubscription = null;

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
        if (_disposed) return;
        if (token != _idToken) {
          // 代际失效：残留的待删标记一并清掉，避免误删下一代的旧回复。
          _pendingRegenerateDelete = false;
          return;
        }
        switch (event) {
          case TokenEvent(:final chunk):
            // 首块到达：执行重生成的旧回复删除（旧气泡被新流自然替代，
            // 不再有「点重新推理气泡消失数秒」空窗）。
            if (_pendingRegenerateDelete) {
              _pendingRegenerateDelete = false;
              _applyRegenerateDelete();
            }
            full.write(chunk);
            ref.read(aiAssistantPartialTextProvider.notifier).state =
                full.toString();
          case SkillStartEvent():
            // 审批已通过、executeStream 即将开始 -> 标记待删旧 assistant
            // （首块 token 到达时才真正删除，见 [_pendingRegenerateDelete]）。
            onApproved?.call();
          case SkillResultEvent(:final result):
            if (result.isSuccess) {
              // 兜底：skill 直接产出结果（无 TokenEvent）时，首块删除未触发，
              // 此处补删旧回复再落新结果，避免新旧并存。
              if (_pendingRegenerateDelete) {
                _pendingRegenerateDelete = false;
                _applyRegenerateDelete();
              }
              final reply =
                  (result as SkillSuccess).value['reply'] as String? ??
                      full.toString();
              await _finalizeAssistant(token, reply);
            } else {
              // 审批拒绝或 Skill 失败 -> 回到就绪态，不残留 partialText；
              // 旧回复未被删（首块未到），待删标记清除。
              _pendingRegenerateDelete = false;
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
              // 零 token 结束：旧回复保留，清除待删标记。
              _pendingRegenerateDelete = false;
              ref.read(aiAssistantPartialTextProvider.notifier).state = '';
            }
          case ErrorEvent(:final error, :final cause):
            _pendingRegenerateDelete = false;
            await _handleError(cause ?? Exception(error));
          case ThinkingEvent():
            break;
          case MessageEvent():
            break;
        }
      },
      onError: (e) async {
        _pendingRegenerateDelete = false;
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
  ///
  /// 纯函数（只读 [_suggestedQuestions] 常量表）——static 以便被
  /// [applyPersonaToState] 等静态工具复用。
  static List<String> suggestedQuestionsFor(String characterName) {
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
