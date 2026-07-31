import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';

/// 高程 / 光晕令牌 — 暗色极光风格用柔光晕替代硬投影。
///
/// 暗色 surface 上 M3 的 elevation 阴影几乎不可见，因此改用品牌主色 /
/// 青绿的半透明 [BoxShadow] 表达悬浮层次。组件层调用时传入语义色
/// （`colorScheme.primary` / `colorScheme.tertiary`），不在此硬编码色值。
abstract final class AppElevation {
  /// 柔光晕：用于卡片 / 按钮 / FAB 的悬浮层次。
  static List<BoxShadow> glow(
    Color color, {
    double opacity = 0.28,
    double blur = 24,
    double spread = -6,
    Offset offset = const Offset(0, 6),
  }) =>
      <BoxShadow>[
        BoxShadow(
          color: color.withValues(alpha: opacity),
          blurRadius: blur,
          spreadRadius: spread,
          offset: offset,
        ),
      ];

  /// 青绿互补光晕（强调态 / 选中态 / 成功态）。
  static List<BoxShadow> auroraGlow({double opacity = 0.35}) => glow(
        AppColors.aurora,
        opacity: opacity,
        blur: 28,
      );

  /// 极淡投影（保留 M3 0.5dp 语义，用于浅色模式兼容）。
  static final List<BoxShadow> hairline = <BoxShadow>[
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.05),
      blurRadius: 1,
      spreadRadius: 0,
      offset: const Offset(0, 0.5),
    ),
  ];
}
