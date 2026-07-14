import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../theme/app_colors.dart';
import '../theme/app_elevation.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';

/// 统一空状态/错误组件 — 暗色极光风格（渐变描边图标 + 光晕 + spring 进入）。
///
/// 用法:
/// ```dart
/// EmptyState(
///   icon: Icons.error_outline,
///   message: '加载失败: 网络异常',
///   onRetry: () => vm.refresh(),
/// )
/// ```
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? retryLabel;
  final VoidCallback? onRetry;

  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.retryLabel,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Center(
      child: Padding(
        // M3: 24dp 容器内边距
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 极光渐变描边图标容器 + 暗色光晕 + spring 进入
            Animate(
              effects: const <Effect<dynamic>>[
                ScaleEffect(
                  duration: AppMotion.medium,
                  curve: AppMotion.spring,
                ),
                FadeEffect(duration: AppMotion.fast),
              ],
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: AppColors.auroraGradient,
                  ),
                  boxShadow:
                      isDark ? AppElevation.auroraGlow(opacity: 0.4) : null,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.surface,
                    ),
                    child: Icon(icon, size: 44, color: scheme.primary),
                  ),
                ),
              ),
            ),
            // M3: 图标下方 24dp 间距
            AppSpacing.gapXl,
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (onRetry != null) ...[
              // M3: 文字下方 24dp 后放按钮
              AppSpacing.gapXl,
              Animate(
                effects: const <Effect<dynamic>>[
                  FadeEffect(
                    duration: AppMotion.medium,
                    delay: AppMotion.fast,
                  ),
                ],
                child: FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(retryLabel ?? '重试'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(120, AppSpacing.textButtonHeight),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
