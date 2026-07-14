import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 模型加载/错误遮罩。
class ModelLoadingOverlay extends StatelessWidget {
  final String message;
  final bool isError;
  final VoidCallback? onRetry;

  const ModelLoadingOverlay({
    super.key,
    required this.message,
    this.isError = false,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      color: scheme.surface.withValues(alpha: 0.85),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isError)
              const CircularProgressIndicator(strokeWidth: 3)
            else
              Icon(Icons.error_outline, size: 40, color: scheme.error),
            AppSpacing.gapMd,
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isError ? scheme.error : scheme.onSurfaceVariant,
              ),
            ),
            if (isError && onRetry != null) ...[
              AppSpacing.gapSm,
              TextButton(
                onPressed: onRetry,
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
