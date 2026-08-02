import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/dynamic_context_selector_provider.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/runtime/oom_exception.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_dialog.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';

/// 润色输入超长上限（E5）：超长草稿截断后再传入模型，避免撑爆 context 窗口。
const int kMaxPolishInputLength = 4000;

/// 智能回复状态源（SSOT）。
///
/// 持有五状态 [SmartReplyState]，错误传播铁律：Service 异常透传 → 本 Notifier
/// [listen] onError 转 [SmartReplyError]，UI 不 bypass filter（[CODEBUDDY.md] 错误传播铁律）。
///
/// 面板化改造（b3/b5/b6）：
/// - 生成仅由 `openPanel` / `refresh` / `setInput`（面板打开时）触发；`build()`
///   不再自动预取，新消息到达不再自动重算（b6）。
/// - `_panelOpen` 门控：面板关闭时输入框变化不触发生成（满足懒加载绑定到点击 AI 图标）。
/// - 候选点击 `applyCandidate` 写入输入框并置 `_suppressNextInput` 冻结本轮重算；
///   冻结仅由「刷新」或「关闭面板后重新编辑」解除（b5，原"面板内手动编辑"因键盘收起
///   不可达，已统一语义，见 E3）。
class SmartReplyNotifier extends Notifier<SmartReplyState> {
  static final _log = const AiSmartReplyLog('SmartReply');

  /// 构造注入会话 id（family 形参）。
  SmartReplyNotifier(this.conversationId);

  /// 会话标识（与 ChatNotifier 同 family key）。
  final String conversationId;

  // ── 计时器 & 订阅 ──

  /// 生成候选的流订阅（终态一次性产出）。
  StreamSubscription<SmartReplyResult>? _sub;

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
  SmartReplyResult? _currentResult;

  /// 底层推理服务引用（[build] 中捕获，供 [cancel] / `onDispose` 使用）。
  ///
  /// 缓存而非在 `onDispose`/`cancel` 内 `ref.read`，是因为 Riverpod 3.x 禁止在
  /// 生命周期回调（onDispose）中再通过 `ref` 访问其他 provider（会触发
  /// `_debugCallbackStack == 0` 断言）；缓存字段即可规避。
  SmartReplyService? _svc;

  /// 取消令牌（Phase 1b）：注入 [SkillContext.cancel]，供 Skill 传播取消信号
  /// （当前为占位 noop，Phase 2/3 接入 CancelScope 后生效）。
  final CancellationToken _cancelToken = const CancellationToken.noop();

  /// 面板是否打开（b3/b6 门控）：仅 true 时允许生成。
  bool _panelOpen = false;

  /// 一次性冻结标志（b5）：候选点击后写入输入框前置位，[setInput] 在 `_panelOpen`
  /// 门控之前先消费，避免输入框 listener 同步触发导致的重算。
  bool _suppressNextInput = false;

  @override
  SmartReplyState build() {
    // 不再 watch chatNotifierProvider：新消息到达不再触发 build 重建 → 不再自动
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
    // 模式回退：上下文回复不可用时回退到输入润色。
    _fallbackModeIfNeeded();

    // 捕获底层推理服务引用（仅在 build 正常阶段用 ref，规避 onDispose 内
    // 再用 ref 触发断言）。后续 [cancel] / onDispose 均直接操作缓存字段。
    _svc = ref.read(smartReplyServiceProvider);

    // 审批桥接：经 globalNavigatorKeyProvider 弹 ApprovalDialog（Phase 1b D）。
    // 管理器按三层逻辑决策：涉 LLM 的 Skill（如 PolishSkill）弹窗，
    // 纯计算 Skill / 全局信任模式直接放行。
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

    ref.onDispose(() {
      // 完整资源回收：除订阅/计时器外，显式取消底层推理流并清空候选，避免
      // provider 被 dispose（如切换会话）后在途 AI 推理泄漏。此处**不**重置
      // state——provider 即将销毁，状态会被丢弃；状态归零仅发生在 openPanel/
      // refresh 等 UI 触发的 [cancel] 路径。
      _sub?.cancel();
      _svc?.cancel();
      _debounce?.cancel();
      _timeout?.cancel();
      _currentResult = null;
    });

    _log.debug(
      'SmartReply 可用性: aiEnabled=$aiEnabled hasChatModel=$hasChatModel',
    );
    if (!aiEnabled) {
      // reason null → 隐藏（全局开关关）。
      return SmartReplyUnavailable(null, _mode, _polishStyle);
    }
    if (!hasChatModel) {
      return SmartReplyUnavailable('聊天模型未下载', _mode, _polishStyle);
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

  /// 取消在途推理 + 重启 debounce 预取（仅面板打开时有效）。
  void _schedulePrefetch() {
    if (!_panelOpen) return;
    _sub?.cancel();
    _debounce?.cancel();
    final delay = _mode == ReplyMode.contextReply
        ? const Duration(milliseconds: 300)
        : const Duration(milliseconds: 500);
    _debounce = Timer(delay, _generate);
  }

  /// 触发一次完整生成：取消旧流 → 清缓存 → Loading → 懒加载 → 终态 → Ready/Error/Unavailable。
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
        state = SmartReplyIdle(_mode, _polishStyle);
        return;
      }
    }
    _sub?.cancel();
    // 取消旧推理的底层原生执行（避免上一条挂起推理的 30s 超时在无人订阅时
    // 成为未捕获异常），新 generateStream 会自行复位取消标志。
    ref.read(smartReplyServiceProvider).cancel();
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
  /// 阶段2 模型就绪后进入 [ModelLoadStage.warming] 并分模式执行——
  /// 润色走 [PolishSkill]，上下文回复走 [SmartReplyService]。
  ///
  /// OOM 分支：加载期若 [OomException] 抛出（后续 phase 的 OOM 门控接入后触发，
  /// 此处防御性捕获），转 [ModelLoadStage.oomRetry] 阶段提示用户释放内存。
  Future<void> _runGenerate() async {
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
        // 文件缺失 → 不可用态（隐藏模式切换、polish 风格等无效交互）。
        if (e.message.contains('不存在') || e.message.contains('无法加载')) {
          state = SmartReplyUnavailable(
            '模型文件缺失，请前往模型设置下载',
            _mode,
            _polishStyle,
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

  /// 上下文回复分支：沿用 [SmartReplyService] 流式生成（终态一次性产出）。
  Future<void> _runContextReply() async {
    final svc = ref.read(smartReplyServiceProvider);
    // 安全网（续 #1）：selectContext 过滤后上下文仍可能为空（消息均为空白/被过滤），
    // contextReply 绝不在空上下文上臆造，直接回退 Idle，不调模型。
    final history = await _buildHistory();
    if (_mode == ReplyMode.contextReply && history.isEmpty) {
      if (ref.mounted && _panelOpen) {
        state = SmartReplyIdle(_mode, _polishStyle);
      }
      _timeout?.cancel();
      return;
    }
    // L-1：30s 超时保护（避免依赖底层引擎超时的单点）。
    final timeout = Timer(const Duration(seconds: 30), () {
      _sub?.cancel();
      _timeout?.cancel();
      _timeout = null;
      if (ref.mounted && _panelOpen) {
        state = SmartReplyError('生成超时', _mode, _polishStyle, _genElapsed());
      }
    });
    _timeout = timeout;
    _log.debug('推理开始: mode=$_mode history=${history.length} input=$_safeInput');
    _startGeneration(svc, history);
  }

  /// 输入润色分支（Phase 1b）：经 [PolishSkill]（Schema 驱动）生成，取代原
  /// [SmartReplyService] 的 `<R>/<NONE>` 标签解析路径。
  ///
  /// 审批拦截：[PolishSkill] 因 [involvesLLM] 触发 LLM，[Skill.requiresApproval]
  /// 默认为 true，首次调用需经 [ApprovalManager] 弹窗审批；拦截逻辑对后续
  /// 高风险 Skill 同样生效。
  /// 取消/超时：取消经 [cancel] → [SmartReplyService.cancel] → [ModelManager.cancelChat]
  /// 取消 chat 槽推理（PolishSkill 复用同一 chat 槽），故能中断；超时经 [Future.timeout]
  /// 兜底保护。
  Future<void> _runPolishViaSkill() async {
    final registry = ref.read(skillRegistryProvider);
    final skill = registry.get('polish');
    if (skill == null) {
      if (ref.mounted && _panelOpen) {
        state = SmartReplyError(
          '未注册 polish 技能',
          _mode,
          _polishStyle,
          _genElapsed(),
        );
      }
      return;
    }
    // 模型加载完成后、调用 Skill 前经 ApprovalManager 决策（D3）。
    _log.info(
      '润色进入: 风格=${_polishStyle?.name ?? 'natural'} 输入=${_safeInput?.trim().isEmpty == true ? '<空>' : '非空'}',
    );
    final approval = await ref
        .read(approvalManagerProvider)
        .request(
          SkillCall(skill, {
            'text': _safeInput ?? '',
            'style': _polishStyle?.name ?? 'natural',
          }),
        );
    if (!approval.approved) {
      // 拒绝 → 不调模型，回到空闲态（AC5）。
      _log.info('润色被审批拦截: approved=false（未调用 LLM）');
      if (ref.mounted && _panelOpen) {
        state = SmartReplyIdle(_mode, _polishStyle);
      }
      return;
    }
    final ctx = SkillContext(
      llm: await ref.read(activeLlmRuntimeProvider.future),
      tools: const ToolRuntime.noop(),
      resources: ref.read(localLlmResourceManagerProvider),
      skills: registry,
      tracer: const AgentTracer.noop(),
      cancel: _cancelToken,
      chatModel: await _resolveChatModelInfo(await _chatModelId()),
    );
    try {
      _log.info('润色调用 PolishSkill.execute（LLM 推理开始）');
      final result = await skill
          .execute(
            SkillInput({
              'text': _safeInput ?? '',
              'style': _polishStyle?.name ?? 'natural',
            }),
            ctx,
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw TimeoutException('润色生成超时'),
          );
      if (!ref.mounted || !_panelOpen) return;
      if (result is SkillFailure) {
        _log.info('润色 SkillFailure: ${result.error}');
        state = SmartReplyError(
          result.error,
          _mode,
          _polishStyle,
          _genElapsed(),
        );
        return;
      }
      final parsed = SkillInput(result.value);
      final action = parsed.getString('action');
      final text = parsed.getStringOrNull('text');
      final reason = parsed.getStringOrNull('reason');
      _log.info(
        '润色结果: action=$action ${action == 'skip' ? 'reason=$reason' : 'text=$text'}',
      );
      if (action == 'skip') {
        state = SmartReplyReady(
          const [],
          _mode,
          _polishStyle,
          _genElapsed(),
          reason,
        );
      } else {
        state = SmartReplyReady(
          [SmartReplyCandidate(text: text ?? '', index: 0)],
          _mode,
          _polishStyle,
          _genElapsed(),
        );
      }
    } on OomException {
      if (!ref.mounted || !_panelOpen) return; // 与 contextReply 路径一致：面板关闭后不写状态
      state = SmartReplyModelLoading(
        ModelLoadStage.oomRetry,
        _mode,
        _polishStyle,
      );
    } on TimeoutException {
      state = SmartReplyError('生成超时', _mode, _polishStyle, _genElapsed());
    } on Object catch (e, st) {
      // 真实异常通过 logger 完整输出（含堆栈），便于排查 Native 层问题。
      _log.error('润色执行异常', error: e, stackTrace: st);
      // 面向用户给出友好文案，不直接暴露底层 LlamaException/Native 错误。
      state = SmartReplyError('润色失败，请稍后重试', _mode, _polishStyle, _genElapsed());
    }
  }

  /// 建立服务调用订阅，开始流式推理。
  ///
  /// 计时起点设在订阅前（仅计模型推理本身），终态通过 onDone/onError 回调写入。
  /// E1/面板门控：listen 回调中先判 [ref.mounted] && [_panelOpen] 再修改 state，
  /// 避免面板关闭后仍在写入。
  void _startGeneration(SmartReplyService svc, List<LlamaChatMessage> history) {
    // 计时起点：仅计真正调模型推理这一段。
    _genStart = DateTime.now();
    _sub = svc
        .generate(
          mode: _mode,
          history: history,
          currentInput: _safeInput,
          polishStyle: _mode == ReplyMode.inputPolish ? _polishStyle : null,
          conversationId: conversationId,
        )
        .listen(
          (result) {
            if (!ref.mounted || !_panelOpen) return;
            // 终态一次性产出：listen 仅累积结果，保持 Loading，待 onDone 转 Ready。
            _currentResult = result;
          },
          onError: (e, st) {
            _timeout?.cancel();
            _timeout = null;
            if (!ref.mounted || !_panelOpen) return;
            // 真实异常通过 logger 完整输出（含堆栈）。
            _log.error('回复生成异常', error: e, stackTrace: st);
            // 面向用户给出友好文案。
            state = SmartReplyError(
              '生成失败，请稍后重试',
              _mode,
              _polishStyle,
              _genElapsed(),
            );
          },
          onDone: () {
            _timeout?.cancel();
            _timeout = null;
            if (!ref.mounted || !_panelOpen) return;
            final result = _currentResult;
            // 无结果 / 候选为空且无 skipReason：生成失败。
            if (result == null ||
                (result.candidates.isEmpty && result.skipReason == null)) {
              state = SmartReplyError(
                'AI 生成失败，点击重试',
                _mode,
                _polishStyle,
                _genElapsed(),
              );
            } else if (result.skipReason != null) {
              // 模型判定原文无需润色，展示原因而非候选列表。
              _log.info('润色跳过: 原因=${result.skipReason}');
              state = SmartReplyReady(
                const [],
                _mode,
                _polishStyle,
                _genElapsed(),
                result.skipReason,
              );
            } else {
              _log.info('生成就绪: 模式=$_mode 候选数=${result.candidates.length}');
              state = SmartReplyReady(
                List.of(result.candidates),
                _mode,
                _polishStyle,
                _genElapsed(),
              );
            }
          },
        );
  }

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

  /// 由聊天历史构造推理上下文（LlamaChatMessage 列表，单条 user 消息承载转写文本）。
  ///
  /// H-1 修复：经 [DynamicContextSelector.selectContext] 取 top-N，再转写为带说话人
  /// 标签的对话记录（[我方] / [对方]）。
  ///
  /// E4（隐私守卫覆盖润色）：`disableChatContext` 为 true 时**入口统一**返回 `[]`，
  /// 润色与建议一视同仁，避免润色模式仍调用 `selectContext` 读取聊天记录。
  ///
  /// 角色语义（L-2 重构）：转写 + 显式标签，模型始终是单纯的「帮我方想回复」的助手。
  Future<List<LlamaChatMessage>> _buildHistory() async {
    if (ref.read(aiContextPrefProvider)) return const [];
    final chat = ref.read(chatNotifierProvider(conversationId));
    if (chat is! ChatLoaded) return const [];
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
    if (transcript.isEmpty) return const [];
    return [
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: transcript),
    ];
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
  /// 写 `controller.text` 会同步触发 ChatInputBar 的 listener → [setInput]，
  /// [setInput] 在 `_panelOpen` 门控**之前**先消费该标志，故不会重算、保留候选。
  void applyCandidate(String text) {
    if (!ref.mounted) return;
    _suppressNextInput = true;
    ref.read(chatInputControllerProvider(conversationId)).text = text;
  }

  /// 切换回复模式（面板打开时即时重 emit；关闭时不生成）。
  ///
  /// 取消上个模式的在途推理（[_sub.cancel]），并归零 [_genStart] / 丢弃旧耗时，
  /// 避免切换瞬间残留上个模式的耗时显示；面板打开时按新模式下发一次重算。
  void setMode(ReplyMode m) {
    if (!ref.mounted) return;
    _mode = m;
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
      SmartReplyUnavailable(:final reason) => SmartReplyUnavailable(
        reason,
        m,
        _polishStyle,
      ),
    };
    if (_panelOpen) _schedulePrefetch();
  }

  /// 切换润色风格（面板打开时即时重 emit；关闭时不生成）。
  ///
  /// 重新下发会先经 [_generate] 重置 [_genStart] 重算耗时，此处先丢弃旧耗时避免
  /// 风格切换瞬间残留与上一次不一致的耗时。
  void setPolishStyle(PolishStyle? s) {
    if (!ref.mounted) return;
    _polishStyle = s;
    // 兜底：从 controller 同步最新草稿到 _lastInput（防止 controller 实例变化
    // / setInput 路径未触发导致 _lastInput 失同步，切风格后停在 Idle 不生成）。
    if (_mode == ReplyMode.inputPolish && _panelOpen) {
      final fresh = ref.read(chatInputControllerProvider(conversationId)).text;
      if (fresh.trim().isNotEmpty) _lastInput = fresh;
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
      SmartReplyUnavailable(:final reason) => SmartReplyUnavailable(
        reason,
        _mode,
        s,
      ),
    };
    if (_mode == ReplyMode.inputPolish && _panelOpen) _schedulePrefetch();
  }

  /// 设置当前输入（用户键入 / 失焦清空）。
  ///
  /// E3：先消费一次性冻结标志（`applyCandidate` 写入触发），冻结期间不重排、保留候选；
  /// 否则正常更新。空输入 → 取消回 Idle；非空 → 仅面板打开时安排 debounce 预取（b6）。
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

  /// 唯一取消入口（UI-05）：取消流 + 取消底层推理 + 清空候选 + 归零耗时 → Idle（耗时隐藏）。
  ///
  /// [resetState] 控制是否将状态归零为 [SmartReplyIdle]：UI 触发的取消（输入框
  /// 清空 / 面板关闭）需要重置状态以驱动面板回到 Idle；但 widget `dispose` 阶段
  /// **禁止**同步修改 provider 状态（Riverpod 在 `finalizeTree` 阶段会抛断言），
  /// 故从 `dispose` 调用时传 `resetState: false`，仅做资源回收，状态重置交由
  /// provider 自身的 [build] / `onDispose` 处理。
  void cancel({bool resetState = true}) {
    if (!ref.mounted) return;
    _sub?.cancel();
    _svc?.cancel();
    _debounce?.cancel();
    // L-1 超时保护计时器随取消一并清理，避免面板关闭后计时器泄漏（虽由
    // _panelOpen 门控不会误报，但应显式回收）。
    _timeout?.cancel();
    _timeout = null;
    _genStart = null;
    _currentResult = null;
    if (resetState) {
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
