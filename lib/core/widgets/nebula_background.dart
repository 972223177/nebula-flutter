import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 全屏背景层 — 中性墨底 + 单层极光微光晕。
///
/// 由两层组成（自下而上）：
/// 1. **中性墨底** — 取 `Theme.of(context).scaffoldBackgroundColor`
///    （暗色 = `AppPalette.background`，所有调色板共享；light = `scheme.surface`）；
/// 2. **左上极光微光晕** — 当前调色板 accent 的弱径向高光（alpha 0.10），
///    只保留一点品牌色温度，不再铺整屏品牌渐变；
/// 3. [child] — 调用方传入的页面内容（铺满整屏）。
///
/// 视觉取舍（P3「去 AI 味」）：旧版是「整屏 主色→亮紫→青绿 对角渐变 + 左右两个
/// 光晕」，任何页面都会带上一层紫调、且与列表面板反复叠加显得「发光过度」。
/// 现在底色恒定中性、品牌色只在一角以极低透明度出现，品牌感靠 CTA / 选中态 /
/// 头像渐变承载，而不是靠整屏氛围。
///
/// 整树包 [RepaintBoundary]，避免子树重建时连带整页重绘。仅 dark mode 注入
/// （light 模式由 [AppTheme] 走 `scheme.surface` 平涂）。
class NebulaBackground extends StatelessWidget {
  /// 子组件（页面内容）。
  final Widget child;

  const NebulaBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // accent 随调色板变化：默认调色板下与 AppColors.aurora 同值。
    final accent = theme.extension<AuroraColors>()?.aurora ?? AppColors.aurora;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: theme.scaffoldBackgroundColor),
          Positioned(
            top: -180,
            left: -140,
            child: IgnorePointer(child: _AuroraHalo(accent, 0.10, 320)),
          ),
          child,
        ],
      ),
    );
  }
}

/// 极光微光晕 — 单层径向渐变圆形。
///
/// 仅视觉装饰、不可交互（[IgnorePointer]）。
class _AuroraHalo extends StatelessWidget {
  final Color color;
  final double opacity;
  final double size;

  const _AuroraHalo(this.color, this.opacity, this.size);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: opacity),
            color.withValues(alpha: 0.0),
          ],
        ),
      ),
    );
  }
}
