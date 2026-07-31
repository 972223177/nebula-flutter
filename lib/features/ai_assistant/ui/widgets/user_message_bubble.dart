import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 用户消息气泡（右对齐，纯文本）。
class UserMessageBubble extends StatelessWidget {
  final String content;

  const UserMessageBubble({super.key, required this.content});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 21-ai-aurora-home：暗色下用 auroraGradient 起点色 @ 0.22 极光倾向。
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          margin: const EdgeInsets.only(left: AppSpacing.xxl, right: AppSpacing.lg),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            color: isDark
                ? auroraColors?.auroraGradient.colors
                        .first
                        .withValues(alpha: 0.22) ??
                    scheme.primaryContainer
                : scheme.primaryContainer,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppSpacing.radiusMd),
              topRight: Radius.circular(AppSpacing.radiusMd),
              bottomLeft: Radius.circular(AppSpacing.radiusMd),
              bottomRight: Radius.circular(AppSpacing.radiusXs),
            ),
          ),
          child: Text(
            content,
            style: theme.textTheme.bodyLarge?.copyWith(
              // 暗色下用 onDeep 前景色与极光主场协调。
              color: isDark
                  ? (auroraColors?.onDeep ?? scheme.onPrimaryContainer)
                  : scheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}
