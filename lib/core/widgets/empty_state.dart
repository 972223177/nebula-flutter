import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/entrance.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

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
    // P3 全改: 暗色下用 auroraColors.aurora 替代 scheme.primary，与极光场协调。
    final auroraColors = theme.extension<AuroraColors>();
    final iconColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;

    return Center(
      child: Padding(
        // M3: 24dp 容器内边距
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 极光渐变描边图标容器 + 暗色光晕 + spring 进入
            Entrance(
              scaleBegin: 0.8,
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // 渐变取 AuroraColors 扩展（随调色板切换）；未注入时不设渐变。
                  gradient: auroraColors?.auroraGradient,
                  boxShadow: isDark
                      ? context.elevationTokens.auroraGlow(
                          auroraColors?.aurora ?? scheme.tertiary,
                          opacity: 0.4,
                        )
                      : null,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.surface,
                    ),
                    child: NebulaIcon(icon, size: 44, color: iconColor),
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
              Entrance(
                delay: AppMotion.fast,
                child: FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const NebulaIcon(Icons.refresh, size: 18),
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
