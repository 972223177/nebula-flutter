import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../../../core/theme/app_spacing.dart';

/// 生成态打字光标的闪烁半周期（毫秒）。
/// 原 500ms 偏慢，调快让打字光标更跟手（reverse 模式下全周期为该值 ×2）。
const _kCursorBlinkMs = 400;

/// AI 消息气泡（左对齐，Markdown 渲染）。
class AiMessageBubble extends StatefulWidget {
  final String content;
  final bool isGenerating;
  final bool showActions;
  final String roleIcon;
  final VoidCallback? onCopy;
  final VoidCallback? onRegenerate;

  const AiMessageBubble({
    super.key,
    required this.content,
    this.isGenerating = false,
    this.showActions = false,
    this.roleIcon = '🤖',
    this.onCopy,
    this.onRegenerate,
  });

  @override
  State<AiMessageBubble> createState() => _AiMessageBubbleState();
}

class _AiMessageBubbleState extends State<AiMessageBubble>
    with SingleTickerProviderStateMixin {
  AnimationController? _cursorAnim;
  bool _cursorVisible = true;

  @override
  void initState() {
    super.initState();
    // 惰性创建：仅正在生成（需要光标）的气泡才持有并运行 ticker，
    // 避免列表里每个气泡都空转一个 AnimationController。
    if (widget.isGenerating) _startCursor();
  }

  void _startCursor() {
    _cursorAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _kCursorBlinkMs),
    )..repeat(reverse: true);
    // 仅在闪烁相位翻转时 setState（每周期 2 次），而非每帧 60fps 全量重建。
    _cursorAnim!.addListener(() {
      final visible = _cursorAnim!.value > 0.5;
      if (visible != _cursorVisible && mounted) {
        setState(() => _cursorVisible = visible);
      }
    });
  }

  void _stopCursor() {
    _cursorAnim?.dispose();
    _cursorAnim = null;
    _cursorVisible = true;
  }

  @override
  void didUpdateWidget(covariant AiMessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isGenerating && _cursorAnim == null) {
      _startCursor();
    } else if (!widget.isGenerating && _cursorAnim != null) {
      _stopCursor();
    }
  }

  @override
  void dispose() {
    _cursorAnim?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头像
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.lg),
            child: CircleAvatar(
              radius: 14,
              backgroundColor: scheme.primaryContainer,
              child: Text(widget.roleIcon, style: const TextStyle(fontSize: 14)),
            ),
          ),
          AppSpacing.gapSm,
          // 气泡
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              margin: const EdgeInsets.only(right: AppSpacing.xxl),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppSpacing.radiusMd),
                  topRight: Radius.circular(AppSpacing.radiusMd),
                  bottomRight: Radius.circular(AppSpacing.radiusMd),
                  bottomLeft: Radius.circular(AppSpacing.radiusXs),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  MarkdownBody(
                    selectable: true,
                    data: widget.content +
                        (widget.isGenerating && _cursorVisible ? ' ▌' : ''),
                    styleSheet: MarkdownStyleSheet(
                      p: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurface,
                      ),
                      code: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.primary,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                      codeblockDecoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      ),
                    ),
                  ),
                  if (widget.showActions) ...[
                    AppSpacing.gapXs,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ActionButton(
                          icon: Icons.copy,
                          label: '复制',
                          color: scheme.onSurfaceVariant,
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: widget.content));
                            HapticFeedback.lightImpact();
                          },
                        ),
                        AppSpacing.gapXs,
                        if (widget.onRegenerate != null)
                          _ActionButton(
                            icon: Icons.refresh,
                            label: '重新生成',
                            color: scheme.onSurfaceVariant,
                            onTap: widget.onRegenerate!,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: color),
      label: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
    );
  }
}
