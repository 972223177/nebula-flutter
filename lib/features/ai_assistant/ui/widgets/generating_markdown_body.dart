import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// 生成态打字光标的闪烁半周期（毫秒）。
/// 原 500ms 偏慢，调快让打字光标更跟手（reverse 模式下全周期为该值 ×2）。
const _kCursorBlinkMs = 400;

/// 生成态消息内容：Markdown 渲染 + 行内尾随打字光标。
///
/// 光标动画（[AnimationController]）由本 widget 自行持有，仅本 widget 挂载时
/// 运行一个 ticker；气泡本身退化为纯展示（[AiMessageBubble] 为 StatelessWidget），
/// 不再管理动画生命周期。
///
/// 仅“正在生成”的气泡（目前即 [StreamingMessageBubble]）才会使用本 widget，
/// 故全页同时只有一个实例、一个 ticker，其余气泡零开销。
class GeneratingMarkdownBody extends StatefulWidget {
  final String content;
  final MarkdownStyleSheet styleSheet;

  const GeneratingMarkdownBody({
    super.key,
    required this.content,
    required this.styleSheet,
  });

  @override
  State<GeneratingMarkdownBody> createState() => _GeneratingMarkdownBodyState();
}

class _GeneratingMarkdownBodyState extends State<GeneratingMarkdownBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cursorAnim;
  bool _cursorVisible = true;

  @override
  void initState() {
    super.initState();
    _cursorAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _kCursorBlinkMs),
    )..repeat(reverse: true);
    // 仅在闪烁相位翻转时 setState（每周期 2 次），而非每帧 60fps 全量重建。
    _cursorAnim.addListener(() {
      final visible = _cursorAnim.value > 0.5;
      if (visible != _cursorVisible && mounted) {
        setState(() => _cursorVisible = visible);
      }
    });
  }

  @override
  void dispose() {
    _cursorAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      selectable: true,
      data: widget.content + (_cursorVisible ? ' ▌' : ''),
      styleSheet: widget.styleSheet,
    );
  }
}
