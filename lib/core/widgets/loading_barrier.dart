import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// 全屏加载遮罩组件。
///
/// 使用 [Stack] 包裹 [child]，在 [isLoading] 或 [isError] 为 true 时
/// 覆盖一个半透明全屏遮罩（[colorScheme.surface] + alpha 0.85）。
///
/// 加载态：显示 [CircularProgressIndicator] + [message]。
/// 错误态：显示 [Icons.error_outline] + [message] + 可选 [TextButton]（重试）。
///
/// 用法：
/// ```dart
/// LoadingBarrier(
///   isLoading: state is Loading,
///   isError: state is Error,
///   message: state.message,
///   onRetry: state is Error ? () => ref.invalidate(provider) : null,
///   child: contentWidget,
/// )
/// ```
class LoadingBarrier extends StatelessWidget {
  /// 是否显示加载态遮罩。
  final bool isLoading;

  /// 是否显示错误态遮罩。
  final bool isError;

  /// 重试回调（错误态可用）。
  final VoidCallback? onRetry;

  /// 遮罩提示文本。
  final String message;

  /// 被遮罩包裹的子组件。
  final Widget child;

  const LoadingBarrier({
    super.key,
    required this.isLoading,
    required this.isError,
    required this.child,
    this.onRetry,
    this.message = '',
  });

  @override
  Widget build(BuildContext context) {
    if (!isLoading && !isError) return child;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Stack(
      children: [
        child,
        // GestureDetector + HitTestBehavior.opaque 吸收遮罩区内所有触摸，
        // 防止穿透到下方 child；子节点（TextButton）仍可正常接收点击事件。
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: Container(
            color: scheme.surface.withValues(alpha: 0.85),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading)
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
        ),
        ),
      ],
    );
  }
}
