import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_hub.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_dialog.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart'
    show isCloudRuntime, resolveActiveRuntime;
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/oom_exception.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/dynamic_context_selector_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/skill/context_reply_skill.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_tracer_provider.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

/// 润色输入超长上限（E5）：超长草稿截断后再传入模型，避免撑爆 context 窗口。
const int kMaxPolishInputLength = 4000;

/// 智能回复状态源（SSOT）。
///
/// 持有五状态 [SmartReplyState]，错误传播铁律：Service 异常透传 -> 本 Notifier
/// [listen] onError 转 [SmartReplyError]，UI 不 bypass filter（[CODEBUDDY.md] 错误传播铁律）。
///
/// 面板化改造（b3/b5/b6）：
/// - 生成仅由 `openPanel` / `refresh` / `setInput`（面板打开时）触发；`build()`
///   不再自动预取，新消息到达不再自动重算（b6）。
/// - `_panelOpen` 门控：面板关闭时输入框变化不触发生成（满足懒加载绑定到点击 AI 图标）。
/// - 候选点击 `applyCandidate` 写入输入框并置 `_suppressNextInput` 冻结本轮重算；
///   冻结仅由「刷新」或「关闭面板后重新编辑」解除（b5，原"面板内手动编辑"因键盘收起
///   不可达，已统一语义，见 E3）。
///
/// AgentHub 接线（Phase 1b+）：润色与上下文回复两条路径统一经 [AgentHub] 编排入口，
/// 审批/Tracer 经 Executor 统一拦截。后续增强 SmartReply（多轮/工具调用）时只需扩展
/// Skill / IntentMap，Notifier 结构不变。
class SmartReplyNotifier extends Notifier<SmartReplyState> {
  static final _log = const AiSmartReplyLog('SmartReply');

  /// 构造注入会话 id（family 形参）。
  SmartReplyNotifier(this.conversationId);

  /// 会话标识（与 ChatNotifier 同 family key）。
  final String conversationId;

  // ── 计时器 & 订阅 ──

  /// 生成候选的流订阅（终态一次性产出）。
  StreamSubscription<SmartReplyResult>? _sub;

  /// AgentHub 事件流订阅（Phase 1b+：SmartReply 经 AgentHub 编排）。
  StreamSubscription<AgentEvent>? _agentSub;

  /// 键盘输入去抖计时器。
  Timer? _debounce;

  /// L-1：在途生成 30s 超时保护（见 [_runGenerate]）。
  Timer? _timeout;

  /// 本次推理起始时间：[_generate] 置位，onDone/onError/超时据此算出
  /// [SmartReplyState.elapsed]；cancel/setMode 归零使 UI 隐藏耗时。
  DateTime? _genStart;
  ReplyMode _mode = ReplyMode.inputPolish;
  PolishStyle? _polishStyle;
  String? _lastInput;
  // ignore: unused_field
  SmartReplyResult? _currentResult;

  /// 上次成功的润色候选（优化版 C 方案）：Ready 态切风格触发重润色时缓存，
  /// 重润色失败回退展示，避免切风格失败丢结果（
  /// [SmartReplyState.elapsed] 保留新耗时语义由 _generate 重置）。
  List<SmartReplyCandidate>? _lastPolishResult;

  /// 底层推理服务引用（[build] 中捕获，供 [cancel] / `onDispose` 使用）。
  ///
  /// 缓存而非在 `onDispose`/`cancel` 内 `ref.read`，是因为 Riverpod 3.x 禁止在
  /// 生命周期回调（onDispose）中再通过 `ref` 访问其他 provider（会触发
  /// `_debugCallbackStack == 0` 断言）；缓存字段即可规避。
  SmartReplyService? _svc;

  /// AgentHub 编排入口（Phase 1b+：SmartReply 经 AgentHub 统一编排）。
  ///
  /// 首次生成时懒构造（[_ensureAgentHub]），runtime 切换时置 null 重建。
  /// 后续增强 SmartReply（多轮/工具调用）时只需扩展 Skill / IntentMap，
  /// Notifier 结构不变。
  AgentHub? _agentHub;

  /// 面板是否打开（b3/b6 门控）：仅 true 时允许生成。
  bool _panelOpen = false;

  /// 一次性冻结标志（b5）：候选点击后写入输入框前置位，[setInput] 在 `_panelOpen`
  /// 门控之前先消费，避免输入框 listener 同步触发导致的重算。
  bool _suppressNextInput = false;

  @override
  SmartReplyState build() {
    // 不再 watch chatNotifierProvider：新消息到达不再触发 build 重建 -> 不再自动
    // 重算（b6）。hasHistory 仅取快照用于模式回退，tab 可用性由 UI 的 _ModeSwitch
    // watch chatNotifier 实时反映。
    final aiState = ref.watch(modelProviderProvider);
    final aiEnabled = aiState is ModelProviderReady && aiState.aiEnabled;
    // 非 embedding（chat）模型 id 集合：抽到闭包外，既清晰又规避嵌套闭包内
    // aiState promotion 失效连带的类型推断异常。
    final chatModelIds = kModelScopeModels
        .where((ModelInfo m) => !m.isEmbedding)
        .map((ModelInfo m) => m.id)
        .toSet();
    final hasChatModel =
        aiState is ModelProviderReady &&
        aiState.downloadedIds.any(chatModelIds.contains);
    // 2026-09-01 云端不要求本地模型：activeLlmRuntimeProvider 解析出云端
    // （specificCloud / adaptive）时，本地「聊天模型未下载」门槛应放行——
    // 否则配置云端但未下载 GGUF 的用户被 SmartReplyUnavailable 挡住，与
    // _runGenerate「云端跳过本地装载」的语义矛盾。未就绪（.value==null）视为
    // 本地（保守，与 isCloudRuntime 同源）。
    // **read 快照而非 watch**：watch 会在 runtime 异步解析（loading→data）时
    // 整树 rebuild 重置生成态（openPanel 后 Loading/Ready 被冲回 Idle，测试与
    // 生产同险）。runtime 晚于 build 解析为云端的补放行由下方 ref.listen 的
    // 门槛自愈分支处理（仅改写 gate-Unavailable 状态，不重建）。
    final isCloud = ref.read(activeLlmRuntimeProvider).value?.isLocal == false;
    final needLocalModel = !isCloud;
    // 模式回退：上下文回复不可用时回退到输入润色。
    _fallbackModeIfNeeded();

    // 接线（gsd1.4 全部接线）：runtime 策略切换（本地<->云端）时 cancel 在途推理
    // 并触发重算，实现「切云端即走云端推理」闭环。_svc 在 _ensureAgentHub 中
    // await activeLlmRuntimeProvider.future 后缓存（runtime 异步解析）。
    ref.listen<AsyncValue<LlmRuntime>>(
      activeLlmRuntimeProvider,
      (previous, next) {
        // 门槛自愈（v14）：runtime 解析为云端时，build 期按「未就绪→本地保守」
        // 快照判的「聊天模型未下载」gate-Unavailable 应放行。仅改写该状态，
        // 不整树 rebuild（避免重置生成态）。
        if (next.value?.isLocal == false &&
            state is SmartReplyUnavailable &&
            (state as SmartReplyUnavailable).reason == '聊天模型未下载') {
          state = SmartReplyIdle(_mode, _polishStyle);
        }
        // 云端配置缺失补判（2026-09-02）：本地「聊天模型未下载」是 build 同步
        // 门槛，而云端 Provider/key/endpoint 缺失须等 runtime 异步解析后才能
        // 判定——补在 runtime 监听处异步校验，使未配置的用户**无论当前 tab /
        // 有无输入**都持续看到「去配置」引导（润色 tab 空输入不再丢失引导，
        // 与建议 tab 常驻一致）。仅改写无内容态（Idle），输入触发的 Loading /
        // Ready 由 _runGenerate 的云端 missing 检查收敛，避免竞态覆盖生成态。
        if (next.value?.isLocal == false && state is SmartReplyIdle) {
          unawaited(_recheckCloudMissing());
        }
        if (previous?.hasValue == true &&
            next.hasValue &&
            !identical(previous!.value, next.value)) {
          _svc?.cancel();
          _agentSub?.cancel();
          _sub?.cancel();
          _agentHub = null;
          _svc = null;
          if (_panelOpen && ref.mounted) {
            _generate();
          }
        }
      },
    );

    ref.onDispose(() {
      // 完整资源回收：除订阅/计时器外，显式取消底层推理流并清空候选，避免
      // provider 被 dispose（如切换会话）后在途 AI 推理泄漏。此处**不**重置
      // state--provider 即将销毁，状态会被丢弃；状态归零仅发生在 openPanel/
      // refresh 等 UI 触发的 [cancel] 路径。
      _agentSub?.cancel();
      _sub?.cancel();
      _svc?.cancel();
      _debounce?.cancel();
      _timeout?.cancel();
      _currentResult = null;
    });

    _log.debug(
      'SmartReply 可用性: aiEnabled=$aiEnabled isCloud=$isCloud '
      'hasChatModel=$hasChatModel needLocalModel=$needLocalModel',
    );
    if (!aiEnabled) {
      // reason null -> 隐藏（全局开关关）。
      return SmartReplyUnavailable(null, _mode, _polishStyle);
    }
    if (needLocalModel && !hasChatModel) {
      return SmartReplyUnavailable(
        '聊天模型未下载',
        _mode,
        _polishStyle,
        null,
        LlmUnavailableReason.notDownloaded,
      );
    }

    // build 不自动预取（b6）：可用性就绪即返回 Idle，生成由面板交互触发。
    return SmartReplyIdle(_mode, _polishStyle);
  }

  /// 当前输入经超长截断（E5），供服务调用安全使用。
  String? get _safeInput {
    final t = _lastInput;
    if (t == null) return null;
    if (t.length <= kMaxPolishInputLength) return t;
    return t.substring(0, kMaxPolishInputLength);
  }

  /// 云端配置缺失异步补判（build 期 runtime 监听处调用，见 listen 分支）。
  ///
  /// build 无法同步完成云端 missing 判定（[cloudConfigMissingReason] 依赖
  /// runtime 异步解析 + [LlmRuntime.checkStatus]），故在 runtime 首次解析为云端
  /// 时异步补判：未配置 Provider/key/endpoint → 将空态（Idle）改写为 Unavailable
  /// 引导（与本地「聊天模型未下载」门槛同级），保证润色 tab 空输入时也有引导。
  Future<void> _recheckCloudMissing() async {
    final missingReason = await cloudConfigMissingReason(ref);
    if (!ref.mounted) return;
    // 竞态防护：await 期间用户已触发生成（Loading/Ready/Error）或已进入其它
    // 不可用态则不改写；仅把仍停在空 Idle 的状态补为「去配置」引导。
    if (missingReason == null || state is! SmartReplyIdle) return;
    state = SmartReplyUnavailable(
      '尚未配置云端 AI 服务，请到「设置 → AI 服务」配置后再试',
      _mode,
      _polishStyle,
      null,
      missingReason,
    );
  }

  /// 取消在途推理 + 重启 debounce 预取（仅面板打开时有效）。
  void _schedulePrefetch() {
    if (!_panelOpen) return;
    _agentSub?.cancel();
    _sub?.cancel();
    _debounce?.cancel();
    final delay = _mode == ReplyMode.contextReply
        ? const Duration(milliseconds: 300)
        : const Duration(milliseconds: 500);
    _debounce = Timer(delay, _generate);
  }

  /// 触发一次完整生成：取消旧流 -> 清缓存 -> Loading -> 懒加载 -> 终态 -> Ready/Error/Unavailable。
  void _generate() {
    // 仅润色模式需要草稿；建议模式允许空草稿（基于聊天记录生成）。
    // 实时从 chatInputControllerProvider 同步 _lastInput（兜底：切风格/模式时
    // setInput 可能未触发或 controller 实例变化导致 _lastInput 失同步，
    // 此处强制读最新草稿，避免一直停在 Idle 不生成）。
    if (_mode == ReplyMode.inputPolish) {
      final fresh = ref.read(chatInputControllerProvider(conversationId)).text;
      if (fresh.trim().isNotEmpty) {
        _lastInput = fresh;
      }
      if (_lastInput == null || _lastInput!.trim().isEmpty) {
        // 不可用引导不随空输入隐藏（2026-09-02）：AI 不可用（未配置 Provider /
        // 模型未下载）是入口级设备事实，与「建议」tab 常驻引导保持一致——润色
        // tab 空输入短路若无条件降 Idle，会把已显示的 Unavailable 吞掉，造成
        // 「切换时引导显示一会就消失」的不一致（建议 tab 有历史重判保住引导）。
        if (state is SmartReplyUnavailable) return;
        state = SmartReplyIdle(_mode, _polishStyle);
        return;
      }
    }
    // 安全网：建议模式必须依赖聊天记录上下文。无可用上下文时不调模型，避免凭空臆造
    // 不符合语境的内容。UI 的「建议」tab 已置灰，此处为 provider 级兜底，防止 mode 被
    // 外部置为 contextReply（如历史被清空）后仍在空上下文上生成。
    if (_mode == ReplyMode.contextReply) {
      final chat = ref.read(chatNotifierProvider(conversationId));
      final hasHistory = chat is ChatLoaded && chat.messages.isNotEmpty;
      final disableCtx = ref.read(aiContextPrefProvider);
      if (!canUseContextReply(
        disableChatContext: disableCtx,
        hasHistory: hasHistory,
      )) {
        // 同润色空输入短路：不可用引导不随「无可用上下文」降级隐藏。
        if (state is SmartReplyUnavailable) return;
        state = SmartReplyIdle(_mode, _polishStyle);
        return;
      }
    }
    _agentSub?.cancel();
    _sub?.cancel();
    // 取消旧推理的底层原生执行（避免上一条挂起推理的 30s 超时在无人订阅时
    // 成为未捕获异常），新 generateStream 会自行复位取消标志。
    _svc?.cancel();
    _currentResult = null;
    state = SmartReplyModelLoading(ModelLoadStage.loading, _mode, _polishStyle);
    // 懒加载（方案1）：首次生成时才把 chat 模型 load 进引擎，加载期间维持 Loading。
    unawaited(_runGenerate());
  }

  /// 模式回退：上下文回复不可用（禁用上下文 / 无历史）时回退到输入润色。
  ///
  /// build() 和 openPanel() 两处调用此方法消除重复。润色为默认优先模式，
  /// 空草稿时停在润色（Idle），用户切到「建议」tab 才基于聊天记录生成。
  void _fallbackModeIfNeeded() {
    final chat = ref.read(chatNotifierProvider(conversationId));
    final hasHistory = chat is ChatLoaded && chat.messages.isNotEmpty;
    final disableCtx = ref.read(aiContextPrefProvider);
    if (_mode == ReplyMode.contextReply &&
        !canUseContextReply(
          disableChatContext: disableCtx,
          hasHistory: hasHistory,
        )) {
      _mode = ReplyMode.inputPolish;
    }
  }

  /// 确保 chat 模型已加载后再生成（懒加载核心）。
  ///
  /// [_ensureChatLoaded] 失败（内存不足 / 文件缺失）转 [SmartReplyError]；
  /// 加载为异步，期间页面可能已退出（provider 卸载），故 await 后判 [Ref.mounted]。
  ///
  /// L-1：启动流时挂 30s 超时保护 [Timer]，超时取消在途流并转 [SmartReplyError]；
  /// onDone/onError 中一并 [Timer.cancel]，[ref.onDispose] 兜底。
  ///
  /// E1（防后台泄漏）：`_ensureChatLoaded` 完成、建立 listen 之前补 `_panelOpen`
  /// 门控；若用户在加载途中关闭面板，`_sub` 尚未建立、`cancel()` 无效，此处直接
  /// return，避免后台继续推理写无 UI 的 state。onDone/onError 同样先判 `_panelOpen`。
  ///
  /// 模型文件缺失时特别处理为 [SmartReplyUnavailable]，避免在面板展示带模式切换的
  /// 错误态（UI-05 / AIGC 合规：无可用模型时应静默降级，不呈现无效交互）。
  /// 两阶段生成：阶段1 确保 chat 模型已加载（[ModelLoadStage.loading]）；
  /// 阶段2 模型就绪后进入 [ModelLoadStage.warming] 并分模式执行--
  /// 润色走 [PolishSkill]，上下文回复走 [ContextReplySkill]（均经 AgentHub 编排）。
  ///
  /// OOM 分支：加载期若 [OomException] 抛出（后续 phase 的 OOM 门控接入后触发，
  /// 此处防御性捕获），转 [ModelLoadStage.oomRetry] 阶段提示用户释放内存。
  Future<void> _runGenerate() async {
    // Phase 10 优化（2026-08-11）+ 决策 3：云端推理（isLocal=false）走网络请求，
    // 不需要本地 chat 模型——跳过阶段1本地装载，消除「好几秒模型装载」假象
    // （用户观察云端推理却等本地 GGUF 装载）。经统一语义 isCloudRuntime 判定。
    final isCloud = await isCloudRuntime(ref);
    if (isCloud) {
      // 云端可用性经统一判定 [cloudConfigMissingReason]（runtime 真实实现决定
      // 原因，与 AI 助手同源）：占位（未配置 Provider）/ noApiKey / invalidEndpoint
      // → 降级 Unavailable（面板引导横幅与 AI 助手一致），避免「未实现」占位。
      final missingReason = await cloudConfigMissingReason(ref);
      if (!ref.mounted || !_panelOpen) return;
      if (missingReason != null) {
        state = SmartReplyUnavailable(
          '尚未配置云端 AI 服务，请到「设置 → AI 服务」配置后再试',
          _mode,
          _polishStyle,
          null,
          LlmUnavailableReason.noProviderConfigured,
        );
        return;
      }
    }
    if (!isCloud) {
      final resources = ref.read(localLlmResourceManagerProvider);
      // 阶段1：冷加载展示 loading 阶段（已加载经 isChatLoaded 短路，跳过）。
      if (!resources.isChatLoaded) {
        state = SmartReplyModelLoading(
          ModelLoadStage.loading,
          _mode,
          _polishStyle,
        );
        try {
          await _ensureChatLoaded();
        } on OomException {
          if (!ref.mounted || !_panelOpen) return;
          state = SmartReplyModelLoading(
            ModelLoadStage.oomRetry,
            _mode,
            _polishStyle,
          );
          return;
        } on ModelLoadException catch (e) {
          if (!ref.mounted || !_panelOpen) return;
          // 文件缺失 -> 不可用态（隐藏模式切换、polish 风格等无效交互）。
          if (e.message.contains('不存在') || e.message.contains('无法加载')) {
            state = SmartReplyUnavailable(
              '模型文件缺失，请前往模型设置下载',
              _mode,
              _polishStyle,
              null,
              LlmUnavailableReason.notDownloaded,
            );
          } else {
            state = SmartReplyError('模型加载失败：$e', _mode, _polishStyle);
          }
          return;
        } on Object catch (e) {
          if (!ref.mounted || !_panelOpen) return;
          state = SmartReplyError('模型加载失败：$e', _mode, _polishStyle);
          return;
        }
      }
    }
    // E1：加载完成后若面板已关闭，不再建立监听，避免后台推理。
    if (!ref.mounted || !_panelOpen) {
      _timeout?.cancel();
      return;
    }
    // 阶段2：模型已就绪，进入 warming（即将生成）。
    state = SmartReplyModelLoading(ModelLoadStage.warming, _mode, _polishStyle);

    if (_mode == ReplyMode.inputPolish) {
      await _runPolishViaSkill();
    } else {
      await _runContextReply();
    }
  }

  // ═══════════════════════════════════════════════════════════════════════
  // AgentHub 编排入口（Phase 1b+）
  // ═══════════════════════════════════════════════════════════════════════

  /// 懒构造 [AgentHub]：从 provider 获取 SkillRegistry（含 PolishSkill）+
  /// SmartReplyService，注册 ContextReplySkill，传入当前 chatModel。
  ///
  /// 从 provider 获取依赖（而非自构造）使测试可 override `skillRegistryProvider`
  /// 注入 FakePolishSkill / _OomPolishSkill，override `smartReplyServiceProvider`
  /// 注入 FakeSmartReplyService。
  /// runtime 切换时由 [ref.listen] 置 null，下次生成自动重建。
  Future<void> _ensureAgentHub() async {
    if (_agentHub != null) return;
    // 审批桥接注入：经 globalNavigatorKeyProvider 弹 ApprovalDialog（Phase 1b D）。
    // 在 build() 之外（本异步方法内）设置，避免 build 期间 `ref.read` 依赖刚被
    // invalidate 的 approvalPreferencesProvider 触发 Riverpod「build 期间刷新」异常。
    // 管理器按三层逻辑决策：涉 LLM 的 Skill（如 PolishSkill / ContextReplySkill）
    // 弹窗，纯计算 Skill / 全局信任模式直接放行。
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
    // service 从 smartReplyServiceProvider 获取（测试可 override）。
    _svc = await ref.read(smartReplyServiceProvider.future);
    // registry 从 skillRegistryProvider 获取（已注册 PolishSkill，测试可 override）。
    final registry = ref.read(skillRegistryProvider);
    // 注册 ContextReplySkill（PolishSkill 已由 skillRegistryProvider 注册）。
    registry.register(ContextReplySkill(service: _svc!));
    final chatModel = await _resolveChatModelInfo(await _chatModelId());
    // v14 对齐 aiassistant：不再裸 await activeLlmRuntimeProvider.future——
    // runtime 未就绪/解析挂起（异常态/平台通道无响应）时永久挂起，面板卡
    // 「模型加载中/AI 推理中」无输出。经 resolveActiveRuntime 有界等待 +
    // 本地回落（与 isCloudRuntime「未就绪视为本地（保守）」同语义）。
    _agentHub = AgentHub(
      registry: registry,
      runtime: await resolveActiveRuntime(ref),
      resources: ref.read(localLlmResourceManagerProvider),
      approval: ref.read(approvalManagerProvider),
      chatModel: chatModel,
      tracer: ref.read(aiAssistantTracerProvider),
      intentMap: IntentMapStrategy({
        'polish': 'polish',
        'context_reply': 'context_reply',
      }),
    );
  }

  /// 消费 [AgentHub.run] 事件流：统一处理 Skill 结果 / 错误 / 超时。
  ///
  /// SmartReply 为单轮单 Skill 场景，事件流序列：
  /// [SkillStartEvent]（审批通过后）-> [SkillResultEvent]（结果）-> [DoneEvent]。
  void _listenAgentEvents(Stream<AgentEvent> events) {
    _genStart = DateTime.now();
    // L-1：30s 超时保护（避免依赖底层引擎超时的单点）。
    _timeout = Timer(const Duration(seconds: 30), () {
      _agentSub?.cancel();
      _svc?.cancel();
      _timeout?.cancel();
      _timeout = null;
      if (ref.mounted && _panelOpen) {
        state = SmartReplyError('生成超时', _mode, _polishStyle, _genElapsed());
      }
    });
    _agentSub = events.listen(
      (event) {
        if (!ref.mounted || !_panelOpen) return;
        switch (event) {
          case SkillStartEvent():
            _log.debug('Skill 开始: ${event.skill}');
          case SkillResultEvent(:final result):
            _handleSkillResult(result);
          case DoneEvent():
            _timeout?.cancel();
            _timeout = null;
          case ErrorEvent(:final error, :final cause):
            _handleError(cause ?? Exception(error));
          case ThinkingEvent():
          case MessageEvent():
          case TokenEvent():
            break;
        }
      },
      onError: (Object e, StackTrace st) {
        _timeout?.cancel();
        _timeout = null;
        if (!ref.mounted || !_panelOpen) return;
        _log.error('AgentHub 推理异常', error: e, stackTrace: st);
        state = SmartReplyError(
          '生成失败，请稍后重试',
          _mode,
          _polishStyle,
          _genElapsed(),
        );
      },
      cancelOnError: true,
    );
  }

  /// 处理 Skill 结果（润色 / 上下文回复统一入口）。
  void _handleSkillResult(SkillResult result) {
    _timeout?.cancel();
    _timeout = null;
    if (!ref.mounted || !_panelOpen) return;
    if (result is SkillFailure) {
      _log.info('Skill 失败: ${result.error}');
      // 优化版 C 方案：润色重推理失败且存在上次成功结果 → 回退展示（不丢结果），
      // 风格 chip 保持新选择，用户可再点一次重试或切回。
      final last = _lastPolishResult;
      if (_mode == ReplyMode.inputPolish &&
          last != null &&
          last.isNotEmpty) {
        _log.warning('重润色失败，回退上次成功结果: ${result.error}');
        state = SmartReplyReady(last, _mode, _polishStyle, _genElapsed());
        return;
      }
      state = SmartReplyError(result.error, _mode, _polishStyle, _genElapsed());
      return;
    }
    final value = SkillInput((result as SkillSuccess).value);
    if (_mode == ReplyMode.inputPolish) {
      final action = value.getString('action');
      final text = value.getStringOrNull('text');
      final reason = value.getStringOrNull('reason');
      _log.info(
        '润色结果: action=$action ${action == 'skip' ? 'reason=$reason' : 'text=$text'}',
      );
      if (action == 'skip') {
        _lastPolishResult = const [];
        state = SmartReplyReady(
          const [],
          _mode,
          _polishStyle,
          _genElapsed(),
          reason,
        );
      } else {
        final candidates = [SmartReplyCandidate(text: text ?? '', index: 0)];
        _lastPolishResult = candidates;
        state = SmartReplyReady(
          candidates,
          _mode,
          _polishStyle,
          _genElapsed(),
        );
      }
      return;
    }
    // 上下文回复：candidates_json 反序列化。
    final candidatesJson = value.getStringOrNull('candidates_json');
    if (candidatesJson == null || candidatesJson.isEmpty) {
      state = SmartReplyError(
        'AI 生成失败，点击重试',
        _mode,
        _polishStyle,
        _genElapsed(),
      );
      return;
    }
    try {
      final list = jsonDecode(candidatesJson) as List;
      final candidates = list
          .map((c) => SmartReplyCandidate(
                text: (c as Map)['text'] as String,
                index: c['index'] as int,
              ))
          .toList();
      _log.info('生成就绪: 模式=$_mode 候选数=${candidates.length}');
      state = SmartReplyReady(candidates, _mode, _polishStyle, _genElapsed());
    } catch (e) {
      _log.error('候选解析失败', error: e);
      state = SmartReplyError(
        'AI 生成失败，点击重试',
        _mode,
        _polishStyle,
        _genElapsed(),
      );
    }
  }

  /// 处理 AgentHub 事件流中的错误（含 OOM）。
  void _handleError(Object error) {
    _timeout?.cancel();
    _timeout = null;
    if (!ref.mounted || !_panelOpen) return;
    if (error is OomException) {
      state = SmartReplyModelLoading(
        ModelLoadStage.oomRetry,
        _mode,
        _polishStyle,
      );
      return;
    }
    _log.error('推理异常', error: error);
    state = SmartReplyError(
      '生成失败，请稍后重试',
      _mode,
      _polishStyle,
      _genElapsed(),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // 两条执行路径
  // ═══════════════════════════════════════════════════════════════════════

  /// 上下文回复分支（Phase 1b+）：经 AgentHub 编排 [ContextReplySkill]。
  ///
  /// ContextReplySkill 包装 [SmartReplyService.generate]，审批/Tracer 经
  /// Executor 统一拦截。当前为薄包装，后续增强可内联 service 逻辑使用 ctx.llm。
  Future<void> _runContextReply() async {
    await _ensureAgentHub();
    final hub = _agentHub;
    if (hub == null) {
      if (ref.mounted && _panelOpen) {
        state = SmartReplyError('编排初始化失败', _mode, _polishStyle, _genElapsed());
      }
      return;
    }
    // 安全网（续 #1）：selectContext 过滤后上下文仍可能为空（消息均为空白/被过滤），
    // contextReply 绝不在空上下文上臆造，直接回退 Idle，不调模型。
    final historyText = await _buildHistoryText();
    if (_mode == ReplyMode.contextReply && historyText.isEmpty) {
      if (ref.mounted && _panelOpen) {
        state = SmartReplyIdle(_mode, _polishStyle);
      }
      _timeout?.cancel();
      return;
    }
    _log.debug('推理开始: mode=$_mode input=$_safeInput');
    final input = AgentInput(
      intent: 'context_reply',
      params: {
        'historyText': historyText,
        'currentInput': _safeInput,
        'conversationId': conversationId,
      },
    );
    _listenAgentEvents(hub.run(input));
  }

  /// 输入润色分支（Phase 1b+）：经 AgentHub 编排 [PolishSkill]（Schema 驱动）。
  ///
  /// 审批拦截：由 Executor 统一拦截（PolishSkill involvesLLM=true -> 首次弹窗），
  /// 不再手动调 ApprovalManager.request。
  /// 取消/超时：取消经 [cancel] -> _agentSub?.cancel + _svc?.cancel；
  /// 超时经 30s Timer 兜底保护。
  Future<void> _runPolishViaSkill() async {
    await _ensureAgentHub();
    final hub = _agentHub;
    if (hub == null) {
      if (ref.mounted && _panelOpen) {
        state = SmartReplyError('编排初始化失败', _mode, _polishStyle, _genElapsed());
      }
      return;
    }
    _log.info(
      '润色进入: 风格=${_polishStyle?.name ?? 'natural'} 输入=${_safeInput?.trim().isEmpty == true ? '<空>' : '非空'}',
    );
    final input = AgentInput(
      intent: 'polish',
      params: {
        'text': _safeInput ?? '',
        'style': _polishStyle?.name ?? 'natural',
      },
    );
    _listenAgentEvents(hub.run(input));
  }

  // ═══════════════════════════════════════════════════════════════════════
  // 辅助方法
  // ═══════════════════════════════════════════════════════════════════════

  /// 由 [_genStart] 推算本次推理耗时；未置位（如模型加载失败早退）返回 null。
  Duration? _genElapsed() =>
      _genStart == null ? null : DateTime.now().difference(_genStart!);

  /// 懒加载 chat 模型到引擎：已就绪则短路（避免重复增加引用计数，[ModelManager]
  /// 加载后常驻至登出 forceUnload / 退出 App），否则触发一次 [ModelManager.load]。
  ///
  /// 选型：优先用户默认模型（[ModelProvider.getDefaultModelId] 含 RAM 路由）；
  /// 若默认模型未下载，回退到任一已落盘的非 embedding 模型（含用户自带 GGUF，
  /// 不再限定 [kModelScopeModels]，使手动导入模型也能被选中并加载）。
  Future<void> _ensureChatLoaded() async {
    final mgr = ref.read(modelManagerProvider);
    if (mgr.isReady) return;
    final model = await _resolveChatModelInfo(await _chatModelId());
    _log.info('懒加载 chat 模型: id=${model.id}');
    // 经 LocalLlmResourceManager 加载（槽位互斥 + 幂等复用 + 闲置卸载），
    // 与 PolishSkill 内 ensureChatLoaded(chatModel) 为同一模型，保证幂等复用
    // 不重复卸载（RUNTIME-02）。
    await ref.read(localLlmResourceManagerProvider).ensureChatLoaded(model);
  }

  /// 解析当前应加载的 chat 模型 id（优先用户默认，回退到任一已下载非 embedding 模型）。
  Future<String> _chatModelId() async {
    final aiState = ref.read(modelProviderProvider);
    final downloaded = aiState is ModelProviderReady
        ? aiState.downloadedIds
        : const <String>[];
    final defaultId = await ref
        .read(modelProviderProvider.notifier)
        .getDefaultModelId();
    return downloaded.contains(defaultId)
        ? defaultId
        : downloaded.firstWhere(
            (id) => id != 'minilm_embed',
            orElse: () => defaultId,
          );
  }

  /// 解析 chat 加载用 [ModelInfo]：已知预置模型（[kModelScopeModels]）直接返回；
  /// 未知 id（用户自带 GGUF）优先从扫描结果取真实 sizeBytes / quant 合成，扫描缺失时
  /// 按 `{dir}/{id}.gguf` 实际字节数兜底。使自带模型能被 [ModelManager.load] 按文件名
  /// 定位并加载（[ModelManager.finalPathFor] 仅依赖 id 拼路径，与下载落盘命名一致）。
  Future<ModelInfo> _resolveChatModelInfo(String id) async {
    for (final m in kModelScopeModels) {
      if (m.id == id) return m;
    }
    final scan = ref.read(modelScanNotifierProvider);
    if (scan is ModelScanDone) {
      for (final s in scan.models) {
        if (s.id == id) {
          return ModelInfo(
            id: s.id,
            name: s.fileName,
            sizeBytes: s.sizeBytes,
            quant: s.quant ?? '未知',
            url: '',
            isEmbedding: s.isEmbedding,
          );
        }
      }
    }
    // 兜底：扫描未覆盖时按真实文件字节数合成（size 仅供内存预检）。
    final size = await ref
        .read(modelStorageRepositoryProvider)
        .sizeBytesForId(id);
    return ModelInfo(id: id, name: id, sizeBytes: size, quant: '未知', url: '');
  }

  /// 由聊天历史构造推理上下文文本（转写的对话记录）。
  ///
  /// H-1 修复：经 [DynamicContextSelector.selectContext] 取 top-N，再转写为带说话人
  /// 标签的对话记录（[我方] / [对方]）。
  ///
  /// E4（隐私守卫覆盖润色）：`disableChatContext` 为 true 时**入口统一**返回空串，
  /// 润色与建议一视同仁，避免润色模式仍调用 `selectContext` 读取聊天记录。
  ///
  /// AgentHub 接线（Phase 1b+）：返回 String 供 [ContextReplySkill] 使用，
  /// 替代原 [_buildHistory] 返回 `List<LlamaChatMessage>` 的旧路径。
  Future<String> _buildHistoryText() async {
    if (ref.read(aiContextPrefProvider)) return '';
    final chat = ref.read(chatNotifierProvider(conversationId));
    if (chat is! ChatLoaded) return '';
    final me = chat.currentUserId;
    final isGroup = ConversationIdUtils.isPrivate(conversationId) == false;
    final selected = await ref
        .read(dynamicContextSelectorProvider)
        .selectContext(
          conversationId: conversationId,
          userId: '$me',
          isGroup: isGroup,
          currentInput: _lastInput,
        );
    final transcript = selected
        .where((m) => m.content.trim().isNotEmpty)
        .map((m) => '${m.senderUid == me ? '[我方]' : '[对方]'} ${m.content}')
        .join('\n');
    return transcript;
  }

  /// 打开面板（b3）：门控置真、以当前输入框文本为锚点、模式回退后触发一次生成。
  void openPanel() {
    if (!ref.mounted) return;
    _panelOpen = true;
    _lastInput = ref.read(chatInputControllerProvider(conversationId)).text;
    _fallbackModeIfNeeded();
    refresh();
  }

  /// 关闭面板（b3/b6）：门控置假、清除在途流、清冻结标志（避免下次开面板沿用旧冻结）。
  void closePanel() {
    if (!ref.mounted) return;
    _panelOpen = false;
    _suppressNextInput = false;
    cancel();
  }

  /// 手动刷新（b6）：先清冻结，再仅当面板打开时重算。
  void refresh() {
    if (!ref.mounted) return;
    _suppressNextInput = false;
    if (!_panelOpen) return;
    _generate();
  }

  /// 候选点击填入输入框（b5）：先置一次性冻结标志，再写 controller。
  ///
  /// 写 `controller.text` 会同步触发 ChatInputBar 的 listener -> [setInput]，
  /// [setInput] 在 `_panelOpen` 门控**之前**先消费该标志，故不会重算、保留候选。
  void applyCandidate(String text) {
    if (!ref.mounted) return;
    _suppressNextInput = true;
    ref.read(chatInputControllerProvider(conversationId)).text = text;
  }

  /// 切换回复模式（面板打开时即时重 emit；关闭时不生成）。
  ///
  /// 取消上个模式的在途推理（[_agentSub.cancel]），并归零 [_genStart] / 丢弃旧耗时，
  /// 避免切换瞬间残留上个模式的耗时显示；面板打开时按新模式下发一次重算。
  void setMode(ReplyMode m) {
    if (!ref.mounted) return;
    _mode = m;
    _agentSub?.cancel();
    _sub?.cancel();
    _genStart = null;
    _currentResult = null;
    // 兜底：从 controller 同步最新草稿到 _lastInput（防止 controller 实例变化
    // / setInput 路径未触发导致 _lastInput 失同步，切风格后停在 Idle 不生成）。
    if (m == ReplyMode.inputPolish && _panelOpen) {
      final fresh = ref.read(chatInputControllerProvider(conversationId)).text;
      if (fresh.trim().isNotEmpty) _lastInput = fresh;
    }
    state = switch (state) {
      SmartReplyIdle() => SmartReplyIdle(m, _polishStyle),
      SmartReplyModelLoading(:final stage) => SmartReplyModelLoading(
        stage,
        m,
        _polishStyle,
      ),
      SmartReplyReady(:final candidates) => SmartReplyReady(
        candidates,
        m,
        _polishStyle,
      ),
      SmartReplyError(:final message) => SmartReplyError(
        message,
        m,
        _polishStyle,
      ),
      SmartReplyUnavailable(:final reason, :final cause) => SmartReplyUnavailable(
        reason,
        m,
        _polishStyle,
        null,
        cause,
      ),
    };
    if (_panelOpen) _schedulePrefetch();
  }

  /// 切换润色风格（面板打开时即时重 emit；关闭时不生成）。
  ///
  /// 优化版 C 方案（2026-08-30）：Ready 态切风格**立即重新润色**（不再静默
  /// prefetch）——润色风格是 prompt 参数，必须重推理才能生效，直接重跑给用户
  /// 明确反馈（切 Loading「AI 推理中...」→ 新风格结果 + 新耗时）。重润色失败
  /// 时回退到上次成功结果（见 [_lastPolishResult]），不丢旧结果。
  void setPolishStyle(PolishStyle? s) {
    if (!ref.mounted) return;
    _polishStyle = s;
    // 兜底：从 controller 同步最新草稿到 _lastInput（防止 controller 实例变化
    // / setInput 路径未触发导致 _lastInput 失同步，切风格后停在 Idle 不生成）。
    if (_mode == ReplyMode.inputPolish && _panelOpen) {
      final fresh = ref.read(chatInputControllerProvider(conversationId)).text;
      if (fresh.trim().isNotEmpty) _lastInput = fresh;
    }
    // Ready 态切风格 → 立即重润色（记录上次成功结果供失败兜底）。
    if (_mode == ReplyMode.inputPolish &&
        _panelOpen &&
        state is SmartReplyReady) {
      _lastPolishResult = (state as SmartReplyReady).candidates;
      _generate();
      return;
    }
    state = switch (state) {
      SmartReplyIdle() => SmartReplyIdle(_mode, s),
      SmartReplyModelLoading(:final stage) => SmartReplyModelLoading(
        stage,
        _mode,
        s,
      ),
      SmartReplyReady(:final candidates) => SmartReplyReady(
        candidates,
        _mode,
        s,
      ),
      SmartReplyError(:final message) => SmartReplyError(message, _mode, s),
      SmartReplyUnavailable(:final reason, :final cause) => SmartReplyUnavailable(
        reason,
        _mode,
        s,
        null,
        cause,
      ),
    };
    if (_mode == ReplyMode.inputPolish && _panelOpen) _schedulePrefetch();
  }

  /// 设置当前输入（用户键入 / 失焦清空）。
  ///
  /// E3：先消费一次性冻结标志（`applyCandidate` 写入触发），冻结期间不重排、保留候选；
  /// 否则正常更新。空输入 -> 取消回 Idle；非空 -> 仅面板打开时安排 debounce 预取（b6）。
  void setInput(String? input) {
    if (!ref.mounted) return;
    if (_suppressNextInput) {
      _suppressNextInput = false;
      _lastInput = input;
      return;
    }
    _lastInput = input;
    if (input == null || input.trim().isEmpty) {
      cancel();
      return;
    }
    if (!_panelOpen) return;
    _schedulePrefetch();
  }

  /// 唯一取消入口（UI-05）：取消流 + 取消底层推理 + 清空候选 + 归零耗时 -> Idle（耗时隐藏）。
  ///
  /// [resetState] 控制是否将状态归零为 [SmartReplyIdle]：UI 触发的取消（输入框
  /// 清空 / 面板关闭）需要重置状态以驱动面板回到 Idle；但 widget `dispose` 阶段
  /// **禁止**同步修改 provider 状态（Riverpod 在 `finalizeTree` 阶段会抛断言），
  /// 故从 `dispose` 调用时传 `resetState: false`，仅做资源回收，状态重置交由
  /// provider 自身的 [build] / `onDispose` 处理。
  void cancel({bool resetState = true}) {
    if (!ref.mounted) return;
    _agentSub?.cancel();
    _sub?.cancel();
    _svc?.cancel();
    _debounce?.cancel();
    // L-1 超时保护计时器随取消一并清理，避免面板关闭后计时器泄漏（虽由
    // _panelOpen 门控不会误报，但应显式回收）。
    _timeout?.cancel();
    _timeout = null;
    _genStart = null;
    _currentResult = null;
    // 不可用引导不清零（2026-09-02）：无输入/关面板触发的取消若无条件归 Idle，
    // 会把云端未配置 / 本地未下载的 Unavailable 引导一并吞掉（与「润色」tab
    // 空输入短路同一问题）。Unavailable 只应由可用性变化（build 重评 / runtime
    // 切换监听）清除；null-reason（全局开关关的隐藏态）不在此列，仍可归零。
    if (resetState && state is! SmartReplyUnavailable) {
      state = SmartReplyIdle(_mode, _polishStyle);
    }
  }

  /// 重试：重新触发一次生成（仅面板打开时有效）。
  void retry() {
    if (!ref.mounted || !_panelOpen) return;
    _generate();
  }
}

/// 智能回复 Provider（family autoDispose，与 chatNotifier 同形态）。
///
/// 注意：因 [ChatPage] 常驻 `ref.watch(smartReplyProvider)` 使 provider 常驻，
/// autoDispose 实际失效；生命周期由 `openPanel` / `closePanel` 而非 dispose 管理。
final smartReplyProvider = NotifierProvider.autoDispose
    .family<SmartReplyNotifier, SmartReplyState, String>(
      SmartReplyNotifier.new,
    );
