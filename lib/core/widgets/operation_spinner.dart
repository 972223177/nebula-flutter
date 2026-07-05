import 'package:flutter/material.dart';

/// 按钮级异步操作 spinner。
///
/// [isLoading] = false 时透传 [child]；
/// [isLoading] = true 时替换为 [SizedBox] + [CircularProgressIndicator]。
///
/// [color] 不传时默认取 `Theme.of(context).colorScheme.primary`。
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

    final effectiveColor =
        color ?? Theme.of(context).colorScheme.primary;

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
