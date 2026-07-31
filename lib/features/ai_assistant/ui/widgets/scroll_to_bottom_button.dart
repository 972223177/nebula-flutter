import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 滚动到底部按钮。当用户上滑查看历史时浮现，自身管理显隐状态，
/// 不触发上级 widget 的 **setState**。
///
/// 必须是 **Stack** 的直接子节点（自身根节点为 **Positioned**）。
class ScrollToBottomButton extends StatefulWidget {
  final ScrollController controller;
  final VoidCallback onTap;

  const ScrollToBottomButton({
    super.key,
    required this.controller,
    required this.onTap,
  });

  @override
  State<ScrollToBottomButton> createState() => _ScrollToBottomButtonState();
}

class _ScrollToBottomButtonState extends State<ScrollToBottomButton> {
  bool _visible = false;
  static const double _followThreshold = 50.0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ScrollToBottomButton old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
      _onScroll();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!widget.controller.hasClients) return;
    // reverse 列表语义：offset 0 = 视觉底部（最新消息），offset 越大越靠近顶部
    // （历史）。只有距底部超过阈值（offset > _followThreshold）才显示「回到底部」
    // 按钮；贴近底部时隐藏。
    final show = widget.controller.offset > _followThreshold;
    if (show != _visible) {
      setState(() => _visible = show);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 21-ai-aurora-home：暗色下用 onDeep 派生底/边/icon，与极光主场协调。
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;
    const inputBarSafeGap =
        AppSpacing.fabMiniSize + AppSpacing.md + AppSpacing.xs;
    return Positioned(
      right: AppSpacing.lg,
      bottom: inputBarSafeGap,
      child: AnimatedScale(
        scale: _visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.center,
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: AppSpacing.fabMiniSize,
            height: AppSpacing.fabMiniSize,
            decoration: BoxDecoration(
              color: isDark
                  ? auroraColors?.onDeep.withValues(alpha: 0.12)
                  : scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
              border: Border.all(
                color: isDark
                    ? (auroraColors?.onDeep.withValues(alpha: 0.16) ??
                        scheme.outlineVariant)
                    : scheme.outlineVariant,
                width: 0.5,
              ),
            ),
            child: Icon(
              Icons.keyboard_arrow_down,
              size: 20,
              color: isDark
                  ? (auroraColors?.onDeep ?? scheme.onSurfaceVariant)
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
