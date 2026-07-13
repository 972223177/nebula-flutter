import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// 生成态消息内容：Markdown 渲染 + 行尾随打字光标。
///
/// ## P1 修复（流式全量重解析 O(n²)）
///
/// 旧实现把光标字符拼进 `MarkdownBody.data`，导致**每 400ms 光标相位翻转**
/// 都要对整段 content 重跑 Markdown 解析（与每个流式 chunk 的重解析叠加，
/// 接近 512 token 上限时整体约 O(n²)）。
///
/// 现把光标抽成独立 [_BlinkingCursor] 子 Widget（自带 ticker），
/// 其相位翻转**只重建光标自身**、不再触发 `MarkdownBody` 重解析；
/// `MarkdownBody` 仅在 `content` 真正变化（流式 chunk）时重建，
/// 且因 H2 隔离，全页同时只有一个气泡重建，不波及 ListView。
class GeneratingMarkdownBody extends StatelessWidget {
  final String content;
  final MarkdownStyleSheet styleSheet;

  const GeneratingMarkdownBody({
    super.key,
    required this.content,
    required this.styleSheet,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        MarkdownBody(
          selectable: true,
          shrinkWrap: true,
          data: content,
          styleSheet: styleSheet,
        ),
        const _BlinkingCursor(),
      ],
    );
  }
}

/// 生成态打字光标：自带 ticker，相位翻转只重建自身，
/// 不触发正文 [MarkdownBody] 重解析（P1 修复的核心隔离点）。
class _BlinkingCursor extends StatefulWidget {
  const _BlinkingCursor();

  @override
  State<_BlinkingCursor> createState() => _BlinkingCursorState();
}

class _BlinkingCursorState extends State<_BlinkingCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..repeat(reverse: true);
    // 仅在闪烁相位翻转时 setState（每周期 2 次），且只重建光标自身。
    _anim.addListener(() {
      final v = _anim.value > 0.5;
      if (v != _visible && mounted) setState(() => _visible = v);
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 用 Opacity 而非条件渲染（_visible ? ' ▌' : ''），
    // 使光标始终占据相同宽度，避免气泡随闪烁抖动。
    return Opacity(
      opacity: _visible ? 1.0 : 0.0,
      child: const Text(
        ' ▌',
        style: TextStyle(height: 1.2),
      ),
    );
  }
}
