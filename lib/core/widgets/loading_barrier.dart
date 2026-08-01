import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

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

  /// 附加动作按钮（错误态可用，渲染在重试按钮之后）。
  ///
  /// 用于承载「去设置 / 清理运存」等按失败原因区分的引导动作，
  /// 与 [onRetry] 正交：onRetry 固定渲染"重试"，actions 渲染业务引导。
  final List<Widget> actions;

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
    this.actions = const [],
    this.message = '',
  });

  @override
  Widget build(BuildContext context) {
    if (!isLoading && !isError) return child;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final aurora = theme.extension<AuroraColors>();

    // 暗色极光：遮罩底色用 seedDeep（与 Scaffold 底色同源），
    // 避免 M3 `scheme.surface`（偏灰）与极光视觉断层。
    final barrierColor = (isDark
            ? (aurora?.seedDeep ?? scheme.surface)
            : scheme.surface)
        .withValues(alpha: 0.92);

    // 箭头/文字颜色：暗色下对 seedDeep 背景用 onDeep，light 回落 scheme。
    final onBarrier = isDark ? (aurora?.onDeep ?? scheme.onSurface) : scheme.onSurface;
    final accent = isDark ? (aurora?.aurora ?? scheme.primary) : scheme.primary;

    return Stack(
      children: [
        child,
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: Container(
            color: barrierColor,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading)
                  CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  )
                else
                  Icon(Icons.error_outline, size: 40, color: scheme.error),
                AppSpacing.gapMd,
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isError ? scheme.error : onBarrier,
                  ),
                ),
                if (isError) ...[
                  if (onRetry != null) ...[
                    AppSpacing.gapSm,
                    TextButton(
                      onPressed: onRetry,
                      child: const Text('重试'),
                    ),
                  ],
                  if (actions.isNotEmpty) ...[
                    AppSpacing.gapSm,
                    ...actions,
                  ],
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
