import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';

import '../data/smart_reply_service.dart';
import '../../chat/providers/chat_notifier.dart';
import '../../model_management/providers/model_provider.dart';
import '../../../core/services/llm/model_manager.dart';
import '../../../core/services/llm/llm_providers.dart';
import 'smart_reply_service_provider.dart';
import 'smart_reply_state.dart';

/// 智能回复状态源（SSOT）。
///
/// 持有六状态 [SmartReplyState]，响应式 watch [chatNotifierProvider] 实现
/// 新消息取消 + 重取，300/500ms debounce 预取，持有并取消 [StreamSubscription]
/// 与 [Timer]，空输入短路，群聊昵称适配。
///
/// 错误传播铁律：Service 异常透传 → 本 Notifier [listen] onError 转
/// [SmartReplyError]，UI 不 bypass filter（[CODEBUDDY.md] 错误传播铁律）。
class SmartReplyNotifier extends Notifier<SmartReplyState> {
  /// 构造注入会话 id（family 形参）。
  SmartReplyNotifier(this.conversationId);

  /// 会话标识（与 ChatNotifier 同 family key）。
  final String conversationId;

  StreamSubscription<List<SmartReplyCandidate>>? _sub;
  Timer? _debounce;
  ReplyMode _mode = ReplyMode.contextReply;
  PolishStyle? _polishStyle;
  String? _lastInput;
  final List<SmartReplyCandidate> _current = [];

  @override
  SmartReplyState build() {
    // 订阅 chatNotifier：新消息到达触发 build 重建 → 取消旧流 + debounce 重取。
    ref.watch(chatNotifierProvider(conversationId));
    final aiState = ref.watch(modelProviderProvider);
    final mgr = ref.watch(modelManagerProvider);

    final aiEnabled = aiState is ModelProviderReady && aiState.aiEnabled;
    final mgrReady = mgr.status.value is ModelLoadStatusReady;

    ref.onDispose(() {
      _sub?.cancel();
      _debounce?.cancel();
    });

    if (!aiEnabled) {
      // reason null → Bar 隐藏（全局开关关）。
      return SmartReplyUnavailable(null, _mode, _polishStyle);
    }
    if (!mgrReady) {
      return SmartReplyUnavailable(
        'AI 未启用 / 模型未加载',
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

  /// 触发一次完整生成：取消旧流 → 清缓存 → Loading → 流式 → Ready/Error。
  void _generate() {
    if (_lastInput == null || _lastInput!.trim().isEmpty) {
      state = SmartReplyIdle(_mode, _polishStyle);
      return;
    }
    _sub?.cancel();
    _current.clear();
    state = SmartReplyLoading(_mode, _polishStyle);
    final svc = ref.read(smartReplyServiceProvider);
    _sub = svc
        .generate(
          mode: _mode,
          history: _buildHistory(),
          currentInput: _lastInput,
          polishStyle: _mode == ReplyMode.inputPolish ? _polishStyle : null,
          conversationId: conversationId,
        )
        .listen(
      (snap) {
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
      onError: (e) =>
          state = SmartReplyError('$e', _mode, _polishStyle),
      onDone: () {
        // _current.isEmpty 两类成因：
        //  - 生成合法返回空候选（极少见）；
        //  - 敏感词全过滤为空（09-SECURITY R-09-02）。
        // 当前统一转「AI 生成失败，点击重试」用户可见失败（非静默），仅作排错区分。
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

  /// 由聊天历史构造推理上下文（LlamaChatMessage 列表）。
  ///
  /// 私聊：peer 消息映射为 user 轮，自身消息映射为 assistant 轮（使模型
  /// 续写「我」的下一句回复建议）；剔除空内容。群聊昵称适配在后续迭代增强。
  List<LlamaChatMessage> _buildHistory() {
    final chat = ref.read(chatNotifierProvider(conversationId));
    if (chat is! ChatLoaded) return const [];
    final me = chat.currentUserId;
    return chat.messages
        .where((m) => m.content.isNotEmpty)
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
    _lastInput = input;
    if (input == null || input.trim().isEmpty) {
      cancel();
      return;
    }
    _schedulePrefetch();
  }

  /// 唯一取消入口（UI-05）：取消流 + 清空候选 → Idle。
  void cancel() {
    _sub?.cancel();
    _debounce?.cancel();
    _current.clear();
    state = SmartReplyIdle(_mode, _polishStyle);
  }

  /// 重试：重新触发一次生成。
  void retry() => _generate();
}

/// 智能回复 Provider（family autoDispose，与 chatNotifier 同形态）。
final smartReplyProvider =
    NotifierProvider.autoDispose.family<SmartReplyNotifier, SmartReplyState,
        String>(SmartReplyNotifier.new);
