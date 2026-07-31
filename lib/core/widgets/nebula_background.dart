import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/app_glow.dart';

/// 全屏暗色极光背景层 — 与应用图标（`nebula_icon.svg`）同源的深紫极光底。
///
/// 由三层叠加组成（自下而上）：
/// 1. [AuroraGradient] — 主品牌色 → 亮紫 → 极光青绿的对角线性渐变；
/// 2. **顶部 seed 微光晕** — `AppColors.seed` 在左上的弱径向高光；
/// 3. **右下 aurora 微光晕** — `AppColors.aurora` 在右下的弱径向高光；
/// 4. [child] — 调用方传入的页面内容（铺满整屏）。
///
/// 整树包 [RepaintBoundary]，避免 [BackdropFilter] / [AuroraGradient] 在
/// 子树重建时连带整页重绘。仅 dark mode 注入（light 模式由 [AppTheme] 走
/// `scheme.surface` 平涂）。
///
/// **使用场景**：作为 `MaterialApp.builder` 内 child 的外层容器（参考
/// `lib/main.dart`），让所有页面浮在极光底上，与启动期 5 端底色
/// （commit `3906751`）和 Android 12+ SplashScreen（commit `433c78b`）保持
/// 视觉一致。
class NebulaBackground extends StatelessWidget {
  /// 子组件（页面内容）。
  final Widget child;

  const NebulaBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    // 极光色随调色板（AppPalette）变化：halo 取 AuroraColors 扩展的 seedDeep /
    // aurora，默认调色板下与既有 AppColors.seedDeep / aurora 像素等价。
    final auroraColors = Theme.of(context).extension<AuroraColors>();
    final seedColor = auroraColors?.seedDeep ?? AppColors.seedDeep;
    final auroraColor = auroraColors?.aurora ?? AppColors.aurora;
    return RepaintBoundary(
      child: Stack(
        children: [
          const Positioned.fill(child: AuroraGradient()),
          Positioned(
            top: -120,
            left: -80,
            child: IgnorePointer(child: _AuroraHalo(seedColor, 0.18, 280)),
          ),
          Positioned(
            bottom: -100,
            right: -60,
            child: IgnorePointer(
              child: _AuroraHalo(auroraColor, 0.12, 260),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// 极光氛围光晕 — 单层径向渐变圆形。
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
