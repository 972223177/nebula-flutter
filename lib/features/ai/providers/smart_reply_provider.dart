import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';

import '../data/smart_reply_service.dart';
import '../providers/dynamic_context_selector_provider.dart';
import '../../chat/providers/chat_notifier.dart';
import '../../conversation/data/conversation_id_utils.dart';
import '../../model_management/providers/model_provider.dart';
import '../../model_management/data/models/model_info.dart';
import '../../model_management/data/repositories/model_storage_repository.dart';
import '../../../core/services/llm/model_manager.dart';
import '../../../core/services/llm/llm_providers.dart';
import 'smart_reply_service_provider.dart';
import 'smart_reply_state.dart';
import '../../../core/utils/nebula_logger.dart';

/// 智能回复状态源（SSOT）。
///
/// 持有六状态 [SmartReplyState]，响应式 watch [chatNotifierProvider] 实现
/// 新消息取消 + 重取，300/500ms debounce 预取，持有并取消 [StreamSubscription]
/// 与 [Timer]，空输入短路，群聊昵称适配。
///
/// 错误传播铁律：Service 异常透传 → 本 Notifier [listen] onError 转
/// [SmartReplyError]，UI 不 bypass filter（[CODEBUDDY.md] 错误传播铁律）。
class SmartReplyNotifier extends Notifier<SmartReplyState> {
  static final _log = NebulaLogger('SmartReply');

  /// 构造注入会话 id（family 形参）。
  SmartReplyNotifier(this.conversationId);

  /// 会话标识（与 ChatNotifier 同 family key）。
  final String conversationId;

  StreamSubscription<List<SmartReplyCandidate>>? _sub;
  Timer? _debounce;
  /// L-1：在途生成 30s 超时保护（见 [_runGenerate]）。
  Timer? _timeout;
  ReplyMode _mode = ReplyMode.contextReply;
  PolishStyle? _polishStyle;
  String? _lastInput;
  final List<SmartReplyCandidate> _current = [];

  @override
  SmartReplyState build() {
    // 订阅 chatNotifier：新消息到达触发 build 重建 → 取消旧流 + debounce 重取。
    ref.watch(chatNotifierProvider(conversationId));
    final aiState = ref.watch(modelProviderProvider);

    final aiEnabled = aiState is ModelProviderReady && aiState.aiEnabled;
    // 懒加载（方案1）：门控不再要求 chat 引擎已 ready（否则进会话永远不可用，
    // 因为 chat 模型是在首次生成时才 load）。仅要求「AI 已启用」且
    // 「至少一个 chat 模型已下载」；真正的引擎 load 延迟到 _ensureChatLoaded。
    final hasChatModel = aiState is ModelProviderReady &&
        aiState.downloadedIds.any(
          (id) => kModelScopeModels.any((m) => m.id == id && !m.isEmbedding),
        );

    ref.onDispose(() {
      _sub?.cancel();
      _debounce?.cancel();
      _timeout?.cancel();
    });

    _log.debug('SmartReply 可用性: aiEnabled=$aiEnabled hasChatModel=$hasChatModel');
    if (!aiEnabled) {
      // reason null → Bar 隐藏（全局开关关）。
      return SmartReplyUnavailable(null, _mode, _polishStyle);
    }
    if (!hasChatModel) {
      return SmartReplyUnavailable(
        '聊天模型未下载',
        _mode,
        _polishStyle,
      );
    }

    // build 不把 _lastInput 作为 watch 依赖（其为实例字段），空输入短路仅在
    // 首次 build（_lastInput 为 null）时生效；后续经 setInput 驱动。
    if (_lastInput == null || _lastInput!.trim().isEmpty) {
      return SmartReplyIdle(_mode, _polishStyle);
    }
    // 非空输入：安排 debounce 预取，立即乐观返回 Loading（首 token 未到前 UI 占位）。
    _schedulePrefetch();
    return SmartReplyLoading(_mode, _polishStyle);
  }

  /// 取消在途推理 + 重启 debounce 预取。
  ///
  /// 旧 _sub（在途流）一并取消，保证新消息到达时旧流不残留幽灵态。
  void _schedulePrefetch() {
    _sub?.cancel();
    _debounce?.cancel();
    final delay = _mode == ReplyMode.contextReply
        ? const Duration(milliseconds: 300)
        : const Duration(milliseconds: 500);
    _debounce = Timer(delay, _generate);
  }

  /// 触发一次完整生成：取消旧流 → 清缓存 → Loading → 懒加载 → 流式 → Ready/Error/Unavailable。
  void _generate() {
    if (_lastInput == null || _lastInput!.trim().isEmpty) {
      state = SmartReplyIdle(_mode, _polishStyle);
      return;
    }
    _sub?.cancel();
    _current.clear();
    state = SmartReplyLoading(_mode, _polishStyle);
    // 懒加载（方案1）：首次生成时才把 chat 模型 load 进引擎，加载期间维持 Loading。
    unawaited(_runGenerate());
  }

  /// 确保 chat 模型已加载后再流式生成（懒加载核心）。
  ///
  /// [_ensureChatLoaded] 失败（内存不足 / 文件缺失）转 [SmartReplyError]；
  /// 加载为异步，期间页面可能已退出（provider 卸载），故 await 后判 [Ref.mounted]。
  ///
  /// L-1：启动流时挂 30s 超时保护 [Timer]，超时取消在途流并转 [SmartReplyError]；
  /// onDone/onError 中一并 [Timer.cancel]，[ref.onDispose] 兜底。
  ///
  /// 模型文件缺失时特别处理为 [SmartReplyUnavailable]，避免在聊天页展示带模式切换的
  /// 错误态（UI-05 / AIGC 合规：无可用模型时应静默降级，不呈现无效交互）。
  Future<void> _runGenerate() async {
    try {
      await _ensureChatLoaded();
    } on ModelLoadException catch (e) {
      if (!ref.mounted) return;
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
      if (!ref.mounted) return;
      state = SmartReplyError('模型加载失败：$e', _mode, _polishStyle);
      return;
    }
    if (!ref.mounted) return;
    final svc = ref.read(smartReplyServiceProvider);
    // L-1：30s 超时保护（避免依赖底层引擎超时的单点）。
    final timeout = Timer(const Duration(seconds: 30), () {
      _sub?.cancel();
      _timeout?.cancel();
      _timeout = null;
      if (ref.mounted) {
        state = SmartReplyError('生成超时', _mode, _polishStyle);
      }
    });
    _timeout = timeout;
    _sub = svc
        .generate(
          mode: _mode,
          history: await _buildHistory(),
          currentInput: _lastInput,
          polishStyle: _mode == ReplyMode.inputPolish ? _polishStyle : null,
          conversationId: conversationId,
        )
        .listen(
      (snap) {
        // 流事件可能在 provider 已卸载（页面退出）后入队到达，先判挂载重入安全。
        if (!ref.mounted) return;
        _current
          ..clear()
          ..addAll(snap);
        state = snap.isEmpty
            ? SmartReplyLoading(_mode, _polishStyle)
            : SmartReplyStreaming(
                List.of(_current),
                _mode,
                _polishStyle,
              );
      },
      onError: (e) {
        _timeout?.cancel();
        _timeout = null;
        if (!ref.mounted) return;
        state = SmartReplyError('$e', _mode, _polishStyle);
      },
      onDone: () {
        _timeout?.cancel();
        _timeout = null;
        // _current.isEmpty 两类成因：
        //  - 生成合法返回空候选（极少见）；
        //  - 敏感词全过滤为空（09-SECURITY R-09-02）。
        // 当前统一转「AI 生成失败，点击重试」用户可见失败（非静默），仅作排错区分。
        if (!ref.mounted) return;
        if (_current.isEmpty) {
          state = SmartReplyError(
            'AI 生成失败，点击重试',
            _mode,
            _polishStyle,
          );
        } else {
          state = SmartReplyReady(
            List.of(_current),
            _mode,
            _polishStyle,
          );
        }
      },
    );
  }

  /// 懒加载 chat 模型到引擎：已就绪则短路（避免重复增加引用计数，[ModelManager]
  /// 加载后常驻至登出 forceUnload / 退出 App），否则触发一次 [ModelManager.load]。
  ///
  /// 选型：优先用户默认模型（[ModelProvider.getDefaultModelId] 含 RAM 路由）；
  /// 若默认模型未下载，回退到任一已下载的 chat 模型（门控已保证至少有一个）。
  Future<void> _ensureChatLoaded() async {
    final mgr = ref.read(modelManagerProvider);
    if (mgr.isReady) return;
    final aiState = ref.read(modelProviderProvider);
    final downloaded = aiState is ModelProviderReady
        ? aiState.downloadedIds
        : const <String>[];
    final defaultId =
        await ref.read(modelProviderProvider.notifier).getDefaultModelId();
    final chatId = downloaded.contains(defaultId)
        ? defaultId
        : downloaded.firstWhere(
            (id) => kModelScopeModels.any((m) => m.id == id && !m.isEmbedding),
            orElse: () => defaultId,
          );
    _log.info('懒加载 chat 模型: id=$chatId');
    await mgr.load(modelInfoById(chatId), slot: ModelSlot.chat);
  }

  /// 由聊天历史构造推理上下文（LlamaChatMessage 列表）。
  ///
  /// H-1 修复：不再直接读 [chatNotifierProvider] 内存 `messages` 全量映射（绕过
  /// 上下文选择），改为经 [DynamicContextSelector.selectContext] 取得 top-N 候选，
  /// 再映射为 LlamaChatMessage。由此让时间衰减 + TF-IDF + 语义融合 + top-N 截断
  /// （H-2）真正生效，避免全量消息喂 LLM（P-1）。
  ///
  /// 角色映射（L-2 保持现状，不过度工程）：自身消息 → assistant 轮（使模型续写
  /// 「我」的下一句回复建议），他人消息 → user 轮；剔除空内容。
  Future<List<LlamaChatMessage>> _buildHistory() async {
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
    return selected
        .where((m) => m.content.trim().isNotEmpty)
        .map(
          (m) => LlamaChatMessage.fromText(
            role: m.senderUid == me
                ? LlamaChatRole.assistant
                : LlamaChatRole.user,
            text: m.content,
          ),
        )
        .toList();
  }

  /// 切换回复模式（即时重 emit 新 mode 的 state，不等待 debounce）。
  void setMode(ReplyMode m) {
    if (!ref.mounted) return;
    _mode = m;
    _sub?.cancel();
    _current.clear();
    state = switch (state) {
      SmartReplyIdle() => SmartReplyIdle(m, _polishStyle),
      SmartReplyLoading() => SmartReplyLoading(m, _polishStyle),
      SmartReplyStreaming(:final candidates) =>
        SmartReplyStreaming(candidates, m, _polishStyle),
      SmartReplyReady(:final candidates) =>
        SmartReplyReady(candidates, m, _polishStyle),
      SmartReplyError(:final message) =>
        SmartReplyError(message, m, _polishStyle),
      SmartReplyUnavailable(:final reason) =>
        SmartReplyUnavailable(reason, m, _polishStyle),
    };
    _schedulePrefetch();
  }

  /// 切换润色风格（即时重 emit 新 polishStyle 的 state）。
  void setPolishStyle(PolishStyle? s) {
    if (!ref.mounted) return;
    _polishStyle = s;
    state = switch (state) {
      SmartReplyIdle() => SmartReplyIdle(_mode, s),
      SmartReplyLoading() => SmartReplyLoading(_mode, s),
      SmartReplyStreaming(:final candidates) =>
        SmartReplyStreaming(candidates, _mode, s),
      SmartReplyReady(:final candidates) =>
        SmartReplyReady(candidates, _mode, s),
      SmartReplyError(:final message) => SmartReplyError(message, _mode, s),
      SmartReplyUnavailable(:final reason) =>
        SmartReplyUnavailable(reason, _mode, s),
    };
    if (_mode == ReplyMode.inputPolish) _schedulePrefetch();
  }

  /// 设置当前输入（用户键入 / 失焦清空）。
  ///
  /// 空输入 → 直接取消回 Idle（取消链 UI-05 失焦/空输入场景）；
  /// 非空 → 安排 debounce 预取。
  void setInput(String? input) {
    if (!ref.mounted) return;
    _lastInput = input;
    if (input == null || input.trim().isEmpty) {
      cancel();
      return;
    }
    _schedulePrefetch();
  }

  /// 唯一取消入口（UI-05）：取消流 + 清空候选 → Idle。
  void cancel() {
    if (!ref.mounted) return;
    _sub?.cancel();
    _debounce?.cancel();
    _current.clear();
    state = SmartReplyIdle(_mode, _polishStyle);
  }

  /// 重试：重新触发一次生成。
  void retry() {
    if (!ref.mounted) return;
    _generate();
  }
}

/// 智能回复 Provider（family autoDispose，与 chatNotifier 同形态）。
final smartReplyProvider =
    NotifierProvider.autoDispose.family<SmartReplyNotifier, SmartReplyState,
        String>(SmartReplyNotifier.new);
