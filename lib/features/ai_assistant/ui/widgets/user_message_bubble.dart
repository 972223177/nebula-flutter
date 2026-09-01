import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';

/// 用户消息气泡（右对齐，纯文本）。
///
/// 2026-09-01：新增**低调复制**——复制 icon 内嵌于气泡右上角
/// （离顶/右边 6dp，避开 4dp 圆角区域，不覆盖圆角效果）。
/// 刻意不像 [AiMessageBubble] 那样在气泡下方排「复制 / 重新生成」按钮组
/// （显眼、含标签），仅提供不抢戏的小号 icon 入口，点击复制并弹 toast。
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
    // 与气泡前景同色系但降透明度，保持低调不抢戏。
    final iconColor = isDark
        ? (auroraColors?.onDeep ?? scheme.onPrimaryContainer)
            .withValues(alpha: 0.55)
        : scheme.onPrimaryContainer.withValues(alpha: 0.55);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          margin: const EdgeInsets.only(
              left: AppSpacing.xxl, right: AppSpacing.lg),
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
          child: Stack(
            children: [
              // 右侧预留复制 icon 空间，避免换行文本钻到 icon 下方。
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg + AppSpacing.xl,
                  AppSpacing.md,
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
              // 右上角内嵌：离顶/右边 6dp > 4dp 圆角，不覆盖圆角效果。
              Positioned(
                top: 6,
                right: 6,
                child: _CopyIconButton(
                  content: content,
                  color: iconColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 复制按钮：紧凑 InkResponse（radius 16 / padding 2），无 [IconButton]
/// 那种自带大点击留白；点击复制 + toast 提示。
class _CopyIconButton extends StatelessWidget {
  final String content;
  final Color color;

  const _CopyIconButton({required this.content, required this.color});

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: content));
    HapticFeedback.lightImpact();
    // 与 chat 气泡复制反馈一致：全局 TopNotification。
    TopNotification.showSuccessCtx(context, '已复制');
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '复制',
      child: InkResponse(
        radius: 16,
        onTap: () => _copy(context),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(Icons.copy_rounded, size: 14, color: color),
        ),
      ),
    );
  }
}
