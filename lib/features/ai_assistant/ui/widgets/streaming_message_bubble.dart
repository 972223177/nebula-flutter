import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';

/// AI 助手的"正在流式生成"bubble（H2 review + PERF-01 节流 + CR-04 reveal 后）。
///
/// 与 [AiMessageBubble] 区别：
/// - **依赖外部 partialText provider** — rebuild 仅在此 provider 变化
/// - **不显示 actions** — 流式时无需复制/重生成按钮
///
/// 设计目标：流式生成期间（100+ chunks）只 rebuild 此 widget，
/// 而非整个 ListView。
///
/// ## PERF-01 节流（2026-08-31）
///
/// 旧实现每 chunk 直接把 `partialText` 传给 `AiMessageBubble` → `MarkdownBody`
/// 全量重解析（O(n²)：字符越多单次解析越慢）。改为 **UI 侧 50ms 窗口节流**：
/// - `ref.watch(partialText)` 仍每 chunk 触发本 widget rebuild（驱动自动滚动，
///   代价极低——本 widget 本身轻量）；
/// - 但 Markdown 渲染文本经 [Timer] 合并到 `_target`，**仅当窗口内最终文本变化
///   才重建 `MarkdownBody`**。典型流式 chunk 间隔 <50ms → 渲染频率降至 ~20fps，
///   长回复尾部卡顿消除。
///
/// ## CR-04 reveal（2026-09-01）
///
/// 本地弱模型（isLocal=true）的纯文本轮改走判别式路径后，回答为**整段一次性
/// 到达**（无逐 chunk 流式）——若直接渲染，UI 丢失打字机效果。此处按「单次
/// flush 增量」判定来源：
/// - **bulk 到达**（增量 > [_bulkThreshold]，local 判别式一次性全量）→ 启动
///   [Timer] 以 [_revealInterval] 节奏逐段 reveal（模拟打字机，与节流同频
///   20fps，不违反 PERF-01 性能约束）；
/// - **流式增量**（增量 ≤ 阈值，cloud 逐 chunk）→ 直接追平显示（真打字机，
///   零延迟，兼容 cloud 自身流式）。
///
/// 光标动画由 [AiMessageBubble] 内部处理（isGenerating=true 触发），
/// 此处不重复，避免动画资源浪费。
class StreamingMessageBubble extends ConsumerStatefulWidget {
  final String roleIcon;

  const StreamingMessageBubble({
    super.key,
    this.roleIcon = '🤖',
  });

  @override
  ConsumerState<StreamingMessageBubble> createState() =>
      _StreamingMessageBubbleState();
}

class _StreamingMessageBubbleState
    extends ConsumerState<StreamingMessageBubble> {
  /// 节流窗口：合并窗口内所有 chunk，窗口结束后统一处理一次。
  static const Duration _throttleWindow = Duration(milliseconds: 50);

  /// bulk 判定阈值：单次 flush 增量超过该字符数视为「整段一次性到达」
  /// （local 判别式），启动本地 reveal 动画；否则视为正常流式增量直接显示。
  static const int _bulkThreshold = 40;

  /// reveal 节奏：与渲染节流同频（50ms，20fps），每 tick 推进 [_revealStep]
  /// 字符（240 字符/s，1000 字符约 4.2s 显示完）。
  static const Duration _revealInterval = Duration(milliseconds: 50);
  static const int _revealStep = 12;

  /// 完整目标文本（节流 flush 后更新，可能含未 reveal 部分）。
  String _target = '';

  /// 已显示字符数（reveal 游标）。渲染文本 = `_target.substring(0, _revealed)`。
  int _revealed = 0;

  /// 最新 partialText（节流中，未处理）。
  String _pending = '';

  /// 节流 Timer（null = 无在途窗口）。
  Timer? _throttle;

  /// bulk reveal 定时器（local 判别式一次性到达时模拟打字机）。
  Timer? _revealTimer;

  /// 当前实际渲染的文本（reveal 游标截断）。
  String get _display => _target.substring(0, _revealed);

  @override
  void dispose() {
    _throttle?.cancel();
    _revealTimer?.cancel();
    super.dispose();
  }

  /// 窗口结束后处理：按「单次增量」判定 bulk / 流式并分发。
  void _flush() {
    _throttle = null;
    final pendingLen = _pending.length;
    if (_pending == _target && pendingLen == _revealed) return; // 无变化
    final delta = pendingLen - _revealed;
    if (delta > _bulkThreshold) {
      // bulk 到达（local 判别式一次性全量）：更新目标并启动 reveal 模拟打字机。
      _target = _pending;
      _startReveal();
    } else {
      // 正常流式增量：直接追平（cloud 逐 chunk 已近实时，无需本地动画）。
      // 同时覆盖文本缩短（partialText 清空）与 reveal 中途来小增量两种情况。
      _stopReveal();
      setState(() {
        _target = _pending;
        _revealed = pendingLen;
      });
    }
  }

  /// 启动（或延续）reveal：每 [_revealInterval] 推进 [_revealStep] 字符，
  /// 追平 [_target] 后自动停止。已在跑则不动（防重复 Timer）。
  void _startReveal() {
    if (_revealTimer != null) return;
    _revealTimer = Timer.periodic(_revealInterval, (_) {
      if (!mounted) return;
      setState(() {
        final next = _revealed + _revealStep;
        _revealed = next > _target.length ? _target.length : next;
        if (_revealed >= _target.length) _stopReveal();
      });
    });
  }

  void _stopReveal() {
    _revealTimer?.cancel();
    _revealTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    // 仅 watch partialText — 流式 chunk 不触发 ListView 整体 rebuild。
    // 节流合并：多次 chunk 只触发一次 MarkdownBody 重建（PERF-01）。
    final partialText = ref.watch(aiAssistantPartialTextProvider);
    if (partialText != _pending) {
      _pending = partialText;
      _throttle?.cancel();
      _throttle = Timer(_throttleWindow, _flush);
    }

    return AiMessageBubble(
      content: _display,
      isGenerating: true,
      showActions: false,
      roleIcon: widget.roleIcon,
    );
  }
}
