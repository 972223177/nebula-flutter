import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// 统一空状态/错误组件。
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

    return Center(
      child: Padding(
        // M3: 24dp 容器内边距
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // M3: 88dp large icon background, full-round (medium shape)
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 44,
                color: scheme.onSurfaceVariant,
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
              FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(retryLabel ?? '重试'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(120, AppSpacing.textButtonHeight),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
