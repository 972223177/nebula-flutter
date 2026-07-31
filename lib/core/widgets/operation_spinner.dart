import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 按钮级异步操作 spinner。
///
/// [isLoading] = false 时透传 [child]；
/// [isLoading] = true 时替换为 [SizedBox] + [CircularProgressIndicator]。
///
/// [color] 不传时默认取 `Theme.of(context).colorScheme.primary`。
/// 暗色下默认走 auroraColors.aurora（与极光场协调），light 保持 scheme.primary。
class OperationSpinner extends StatelessWidget {
  const OperationSpinner({
    super.key,
    required this.isLoading,
    required this.child,
    this.size = 20,
    this.strokeWidth = 2,
    this.color,
  });

  final bool isLoading;
  final Widget child;
  final double size;
  final double strokeWidth;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (!isLoading) return child;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // P3 全改: 暗色下用 auroraColors.aurora 与极光场协调；light 保持 scheme.primary。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final defaultColor = (isDark && auroraColors != null)
        ? auroraColors.aurora
        : scheme.primary;
    final effectiveColor = color ?? defaultColor;

    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        color: effectiveColor,
      ),
    );
  }
}
