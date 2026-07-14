import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_elevation.dart';

/// 极光柔光容器 — 暗色极光风格的层次表达。
///
/// 替代 M3 在暗色下几乎不可见的硬投影，用品牌主色 / 青绿的半透明
/// 光晕表现卡片、按钮、FAB 的悬浮层次。颜色一律来自语义色，
/// 不在此硬编码具体色值。
class AppGlow extends StatelessWidget {
  /// 子组件。
  final Widget child;

  /// 光晕颜色（传 `colorScheme.primary` / `colorScheme.tertiary`）。
  final Color glowColor;

  /// 光晕不透明度。
  final double opacity;

  /// 模糊半径。
  final double blur;

  /// 扩散半径。
  final double spread;

  /// 光晕偏移。
  final Offset offset;

  /// 圆角（与子组件外框对齐，避免光晕溢出直角）。
  final BorderRadius? borderRadius;

  const AppGlow({
    super.key,
    required this.child,
    required this.glowColor,
    this.opacity = 0.25,
    this.blur = 24,
    this.spread = -6,
    this.offset = const Offset(0, 6),
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: AppElevation.glow(
          glowColor,
          opacity: opacity,
          blur: blur,
          spread: spread,
          offset: offset,
        ),
      ),
      child: child,
    );
  }
}

/// 轻玻璃表面 — 半透明 + 背景模糊，用于悬浮层（AppBar / BottomBar）。
///
/// 与纯 glassmorphism 不同，此处模糊度克制（默认 12），仅提供
/// 极光风格所需的"磨砂"质感，性能开销可控。
class GlassSurface extends StatelessWidget {
  /// 子组件。
  final Widget child;

  /// 表面填充色（通常传 `colorScheme.surface` 的半透明变体）。
  final Color color;

  /// 背景模糊半径。
  final double blur;

  /// 圆角。
  final BorderRadius borderRadius;

  /// 内边距。
  final EdgeInsets padding;

  const GlassSurface({
    super.key,
    required this.child,
    required this.color,
    this.blur = 12,
    this.borderRadius = BorderRadius.zero,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(color: color),
          child: child,
        ),
      ),
    );
  }
}

/// 极光渐变装饰 — 用于背景光晕、按钮高光、空状态插画底。
class AuroraGradient extends StatelessWidget {
  /// 子组件（可选）。
  final Widget? child;

  /// 对齐起点。
  final Alignment begin;

  /// 对齐终点。
  final Alignment end;

  const AuroraGradient({
    super.key,
    this.child,
    this.begin = Alignment.topLeft,
    this.end = Alignment.bottomRight,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: begin,
          end: end,
          colors: AppColors.auroraGradient,
        ),
      ),
      child: child,
    );
  }
}
