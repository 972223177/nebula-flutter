import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 滚动到底部按钮。当用户上滑查看历史时浮现。
class ScrollToBottomButton extends StatelessWidget {
  final VoidCallback onTap;
  final bool visible;

  const ScrollToBottomButton({
    super.key,
    required this.onTap,
    required this.visible,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedScale(
      scale: visible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: Positioned(
        right: AppSpacing.lg,
        bottom: AppSpacing.lg,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: AppSpacing.fabMiniSize,
            height: AppSpacing.fabMiniSize,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outlineVariant, width: 0.5),
            ),
            child: Icon(
              Icons.keyboard_arrow_down,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
