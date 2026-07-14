import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 滚动到底部按钮。当用户上滑查看历史时浮现。
///
/// 必须是 [Stack] 的直接子节点（自身根节点为 [Positioned]）。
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
    // 输入栏用 bottomNavigationBar 后，按钮需浮在输入栏**上方**而非压在上面。
    // 距 Stack 底 = 输入栏最小高度（约 56）+ 安全区下边距 + lg 呼吸空间。
    // Positioned 必须直接挂在 Stack 下；AnimatedScale 内部会包一层 Transform，
    // 不能作为 Positioned 的祖先，否则 ParentData 类型不兼容。
    const inputBarSafeGap =
        AppSpacing.fabMiniSize + AppSpacing.md + AppSpacing.xs;
    return Positioned(
      right: AppSpacing.lg,
      bottom: inputBarSafeGap,
      child: AnimatedScale(
        scale: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.center,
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
