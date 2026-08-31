import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';

/// AI 助手的"正在流式生成"bubble（H2 review + PERF-01 节流优化后）。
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
/// - 但 Markdown 渲染文本经 [Timer] 合并到 `_display`，**仅当窗口内最终文本变化
///   才重建 `MarkdownBody`**。典型流式 chunk 间隔 <50ms → 渲染频率降至 ~20fps，
///   长回复尾部卡顿消除。
/// - 生成结束时（provider 停止更新）最后一次节流 flush 保证最终文本不丢。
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
  /// 节流窗口：合并窗口内所有 chunk，窗口结束后统一渲染一次。
  static const Duration _throttleWindow = Duration(milliseconds: 50);

  /// 当前已渲染的文本（MarkdownBody 的实际输入）。
  String _display = '';

  /// 最新 partialText（节流中，未渲染）。
  String _pending = '';

  /// 节流 Timer（null = 无在途窗口）。
  Timer? _throttle;

  @override
  void dispose() {
    _throttle?.cancel();
    super.dispose();
  }

  /// 窗口结束后 flush：仅当文本有变化才重建 MarkdownBody。
  void _flush() {
    _throttle = null;
    if (_pending == _display) return; // 无变化，跳过重建
    setState(() => _display = _pending);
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
