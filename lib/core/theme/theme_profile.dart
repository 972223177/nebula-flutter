import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';

/// 形状令牌（ThemeExtension）——把「圆角 / 是否用渐变」从编译期常量升级为
/// 可替换主题令牌。
///
/// 设计取舍（Gate A P1-2）：只抽象**形状**与**装饰开关**，不抽象字号 / 密度
/// （Typography / Density 延后到确需时再引入），避免为「未来可能需要」过度工程化。
///
/// 默认值 [standard] 与既有 [AppSpacing] 数值一一对应，因此注册本扩展**不改变
/// 任何既有渲染结果**；组件迁移到 `Theme.of(context).extension<ShapeTokens>()`
/// 后，换 profile 即可整体改圆角风格（如方角 / 更圆）。
@immutable
class ShapeTokens extends ThemeExtension<ShapeTokens> {
  /// 超小圆角（2dp）。
  final double xs;

  /// 小圆角（8dp，Chip / 小按钮）。
  final double sm;

  /// 中圆角（12dp，Card / 输入框）。
  final double md;

  /// 大圆角（16dp，FAB / 通用容器）。
  final double lg;

  /// 超大圆角（28dp，Dialog / Sheet / Drawer）。
  final double xl;

  /// 是否允许使用品牌渐变装饰（P3 可整体关掉「满屏渐变」观感）。
  final bool gradientEnabled;

  const ShapeTokens({
    required this.xs,
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
    required this.gradientEnabled,
  });

  /// 现有 Material 3 观感（与 [AppSpacing] 圆角令牌一致）。
  static const ShapeTokens standard = ShapeTokens(
    xs: AppSpacing.radiusXs,
    sm: AppSpacing.radiusSm,
    md: AppSpacing.radiusMd,
    lg: AppSpacing.radiusLg,
    xl: AppSpacing.radiusXl,
    gradientEnabled: true,
  );

  /// [xs] 的圆角对象（省去调用方 `BorderRadius.circular(tokens.xs)`）。
  BorderRadius get radiusXs => BorderRadius.circular(xs);

  /// [sm] 的圆角对象。
  BorderRadius get radiusSm => BorderRadius.circular(sm);

  /// [md] 的圆角对象。
  BorderRadius get radiusMd => BorderRadius.circular(md);

  /// [lg] 的圆角对象。
  BorderRadius get radiusLg => BorderRadius.circular(lg);

  /// [xl] 的圆角对象。
  BorderRadius get radiusXl => BorderRadius.circular(xl);

  @override
  ShapeTokens copyWith({
    double? xs,
    double? sm,
    double? md,
    double? lg,
    double? xl,
    bool? gradientEnabled,
  }) {
    return ShapeTokens(
      xs: xs ?? this.xs,
      sm: sm ?? this.sm,
      md: md ?? this.md,
      lg: lg ?? this.lg,
      xl: xl ?? this.xl,
      gradientEnabled: gradientEnabled ?? this.gradientEnabled,
    );
  }

  @override
  ShapeTokens lerp(ThemeExtension<ShapeTokens>? other, double t) {
    if (other is! ShapeTokens) return this;
    return ShapeTokens(
      xs: lerpDouble(xs, other.xs, t)!,
      sm: lerpDouble(sm, other.sm, t)!,
      md: lerpDouble(md, other.md, t)!,
      lg: lerpDouble(lg, other.lg, t)!,
      xl: lerpDouble(xl, other.xl, t)!,
      // 布尔开关不做插值：过半即切换。
      gradientEnabled: t < 0.5 ? gradientEnabled : other.gradientEnabled,
    );
  }
}

/// 高程令牌（ThemeExtension）——把「柔光晕」从固定值升级为可调令牌。
///
/// [glow] / [auroraGlow] 的默认参数与 [AppElevation] 完全一致，`glowEnabled`
/// 为 true、`intensity` 为 1.0 时**输出逐字节等价**；profile 层可整体关闭光晕
/// （P3「去掉满屏辉光」）或整体调弱，无需逐组件改数值。
@immutable
class ElevationTokens extends ThemeExtension<ElevationTokens> {
  /// 是否启用柔光晕（false = 完全平铺，阴影列表为空）。
  final bool glowEnabled;

  /// 光晕强度系数（1.0 = 令牌默认；0.5 = 半强；0 等价于关闭）。
  final double intensity;

  const ElevationTokens({required this.glowEnabled, required this.intensity});

  /// 现有暗色极光观感（全强光晕）。
  static const ElevationTokens standard = ElevationTokens(
    glowEnabled: true,
    intensity: 1.0,
  );

  /// 无光晕（纯平铺，用于「零辉光」profile）。
  static const ElevationTokens flat = ElevationTokens(
    glowEnabled: false,
    intensity: 0,
  );

  bool get _effective => glowEnabled && intensity > 0;

  /// 柔光晕；[glowEnabled] 为 false 或 [intensity] 为 0 时返回空列表
  /// （调用方无需判空，直接传给 `boxShadow` 即可）。
  List<BoxShadow> glow(
    Color color, {
    double opacity = 0.28,
    double blur = 24,
    double spread = -6,
    Offset offset = const Offset(0, 6),
  }) {
    if (!_effective) return const <BoxShadow>[];
    return AppElevation.glow(
      color,
      opacity: opacity * intensity,
      blur: blur * intensity,
      spread: spread,
      offset: offset,
    );
  }

  /// 强调色光晕；语义与 [AppElevation.auroraGlow] 一致（可被 profile 关闭）。
  List<BoxShadow> auroraGlow(Color color, {double opacity = 0.35}) {
    if (!_effective) return const <BoxShadow>[];
    return AppElevation.auroraGlow(color, opacity: opacity * intensity);
  }

  @override
  ElevationTokens copyWith({bool? glowEnabled, double? intensity}) {
    return ElevationTokens(
      glowEnabled: glowEnabled ?? this.glowEnabled,
      intensity: intensity ?? this.intensity,
    );
  }

  @override
  ElevationTokens lerp(ThemeExtension<ElevationTokens>? other, double t) {
    if (other is! ElevationTokens) return this;
    return ElevationTokens(
      glowEnabled: t < 0.5 ? glowEnabled : other.glowEnabled,
      intensity: lerpDouble(intensity, other.intensity, t)!,
    );
  }
}

/// 主题档案：一套「可换的皮肤」= 调色板 + 形状 + 高程。
///
/// [AppTheme.build] 由本档案 + 亮度构建 [ThemeData]；组件只读
/// `Theme.of(context).extension<ShapeTokens>()` / `extension<ElevationTokens>()`。
/// 后续若要新增「密度 / 字号」令牌，在此追加字段（Gate A P1-2：暂不引入）。
@immutable
class ThemeProfile {
  /// 品牌色族（见 [AppPalette]）。
  final AppPalette palette;

  /// 圆角 / 渐变开关。
  final ShapeTokens shape;

  /// 光晕强度 / 开关。
  final ElevationTokens elevation;

  const ThemeProfile({
    required this.palette,
    this.shape = ShapeTokens.standard,
    this.elevation = ElevationTokens.standard,
  });

  ThemeProfile copyWith({
    AppPalette? palette,
    ShapeTokens? shape,
    ElevationTokens? elevation,
  }) {
    return ThemeProfile(
      palette: palette ?? this.palette,
      shape: shape ?? this.shape,
      elevation: elevation ?? this.elevation,
    );
  }
}
