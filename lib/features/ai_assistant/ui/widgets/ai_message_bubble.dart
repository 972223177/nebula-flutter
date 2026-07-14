import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_spacing.dart';
import 'generating_markdown_body.dart';

/// AI 消息气泡（左对齐，Markdown 渲染）。纯展示组件，不含动画逻辑；
/// 生成态光标由 [GeneratingMarkdownBody] 独立持有。
class AiMessageBubble extends StatelessWidget {
  final String content;
  final bool isGenerating;
  final bool showActions;
  final String roleIcon;
  final VoidCallback? onRegenerate;

  const AiMessageBubble({
    super.key,
    required this.content,
    this.isGenerating = false,
    this.showActions = false,
    this.roleIcon = '🤖',
    this.onRegenerate,
  });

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
            child: Container(
              // 暗色极光：AI 头像外裹品牌主色微光，与好友/会话头像统一。
              // 小头像(28dp)需用 spread:0 让光晕真正外扩，否则默认 -6 收缩在暗色下不可见。
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: AppElevation.glow(
                  scheme.primary,
                  opacity: 0.4,
                  blur: 16,
                  spread: 0,
                ),
              ),
              child: CircleAvatar(
                radius: 14,
                backgroundColor: scheme.primaryContainer,
                child: Text(roleIcon, style: const TextStyle(fontSize: 14)),
              ),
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
                  _messageContent(theme, scheme),
                  if (showActions) ...[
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
                            Clipboard.setData(ClipboardData(text: content));
                            HapticFeedback.lightImpact();
                          },
                        ),
                        AppSpacing.gapXs,
                        if (onRegenerate != null)
                          _ActionButton(
                            icon: Icons.refresh,
                            label: '重新生成',
                            color: scheme.onSurfaceVariant,
                            onTap: onRegenerate!,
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

  /// 消息正文：生成态用 [GeneratingMarkdownBody]（自带光标动画），
  /// 否则用纯 [MarkdownBody]。styleSheet 在此集中构建，两分支共用。
  Widget _messageContent(ThemeData theme, ColorScheme scheme) {
    final styleSheet = MarkdownStyleSheet(
      p: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
      code: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.primary,
        backgroundColor: scheme.surfaceContainerHighest,
      ),
      codeblockDecoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
    );

    if (isGenerating) {
      return GeneratingMarkdownBody(content: content, styleSheet: styleSheet);
    }
    return MarkdownBody(
      selectable: true,
      data: content,
      styleSheet: styleSheet,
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
