import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';

void main() {
  group('ShapeTokens', () {
    test('standard 应与 AppSpacing 圆角令牌一致', () {
      expect(ShapeTokens.standard.xxs, AppSpacing.radiusXxs);
      expect(ShapeTokens.standard.xs, AppSpacing.radiusXs);
      expect(ShapeTokens.standard.full, AppSpacing.radiusFull);
      expect(ShapeTokens.standard.sm, AppSpacing.radiusSm);
      expect(ShapeTokens.standard.md, AppSpacing.radiusMd);
      expect(ShapeTokens.standard.lg, AppSpacing.radiusLg);
      expect(ShapeTokens.standard.xl, AppSpacing.radiusXl);
      expect(ShapeTokens.standard.gradientEnabled, isTrue);
    });

    test('圆角 getter 应 与对应数值等值', () {
      const tokens = ShapeTokens(
        xxs: 2,
        xs: 4,
        sm: 8,
        md: 12,
        lg: 16,
        xl: 28,
        full: 999,
        gradientEnabled: true,
      );
      expect(tokens.radiusXxs, BorderRadius.circular(2));
      expect(tokens.radiusXs, BorderRadius.circular(4));
      expect(tokens.radiusSm, BorderRadius.circular(8));
      expect(tokens.radiusMd, BorderRadius.circular(12));
      expect(tokens.radiusLg, BorderRadius.circular(16));
      expect(tokens.radiusXl, BorderRadius.circular(28));
      expect(tokens.radiusFull, BorderRadius.circular(999));
    });

    test('copyWith 应 只改指定字段', () {
      final next = ShapeTokens.standard.copyWith(md: 20, gradientEnabled: false);

      expect(next.md, 20);
      expect(next.gradientEnabled, isFalse);
      expect(next.sm, ShapeTokens.standard.sm);
      expect(next.xl, ShapeTokens.standard.xl);
    });

    test('lerp 应 插值数值、过半切换布尔开关', () {
      const square = ShapeTokens(
        xxs: 0,
        xs: 0,
        sm: 0,
        md: 0,
        lg: 0,
        xl: 0,
        full: 0,
        gradientEnabled: false,
      );

      final mid = ShapeTokens.standard.lerp(square, 0.5);
      expect(mid.md, AppSpacing.radiusMd / 2);
      // 布尔开关在 t >= 0.5 时切到目标值（不做插值）
      expect(mid.gradientEnabled, isFalse);

      final early = ShapeTokens.standard.lerp(square, 0.49);
      expect(early.gradientEnabled, isTrue);
    });

    test('lerp 与不同类型 应 返回自身', () {
      expect(ShapeTokens.standard.lerp(null, 0.5), ShapeTokens.standard);
    });
  });

  group('ElevationTokens', () {
    const color = Color(0xFF00B8A9);

    test('standard 的 glow 应与 AppElevation.glow 完全等价', () {
      expect(
        ElevationTokens.standard.glow(color),
        AppElevation.glow(color),
      );
      expect(
        ElevationTokens.standard.glow(color, opacity: 0.4, blur: 12),
        AppElevation.glow(color, opacity: 0.4, blur: 12),
      );
      expect(
        ElevationTokens.standard.auroraGlow(color),
        AppElevation.auroraGlow(color),
      );
    });

    test('flat 应 返回空阴影列表（关闭光晕）', () {
      expect(ElevationTokens.flat.glow(color), isEmpty);
      expect(ElevationTokens.flat.auroraGlow(color), isEmpty);
    });

    test('intensity 应 线性缩放透明度', () {
      final half = ElevationTokens.standard.copyWith(intensity: 0.5);
      final halfShadow = half.glow(color).single;
      final fullShadow = ElevationTokens.standard.glow(color).single;

      expect(halfShadow.color.a, closeTo(fullShadow.color.a / 2, 1e-6));
      expect(halfShadow.blurRadius, 12);
    });

    test('copyWith / lerp 行为', () {
      final next = ElevationTokens.standard.copyWith(intensity: 0.25);
      expect(next.intensity, 0.25);
      expect(next.glowEnabled, isTrue);

      final mid = ElevationTokens.standard.lerp(ElevationTokens.flat, 0.5);
      expect(mid.intensity, 0.5);
      expect(mid.glowEnabled, isFalse);
      expect(
        ElevationTokens.standard.lerp(ElevationTokens.flat, 0.49).glowEnabled,
        isTrue,
      );
      expect(ElevationTokens.standard.lerp(null, 0.5), ElevationTokens.standard);
    });
  });

  group('ThemeProfile 与 AppTheme.build', () {
    test('copyWith 应 只改指定字段', () {
      const profile = ThemeProfile(palette: AppPalette.aurora);
      final next = profile.copyWith(palette: AppPalette.moss);

      expect(next.palette, AppPalette.moss);
      expect(next.shape, profile.shape);
      expect(next.elevation, profile.elevation);
    });

    testWidgets('build 应 把 shape / elevation 注册为 ThemeExtension', (tester) async {
      const profile = ThemeProfile(
        palette: AppPalette.ink,
        shape: ShapeTokens(
          xxs: 0,
          xs: 4,
          sm: 8,
          md: 8,
          lg: 12,
          xl: 16,
          full: 999,
          gradientEnabled: false,
        ),
        elevation: ElevationTokens.flat,
      );
      final theme = AppTheme.build(profile, Brightness.dark);

      expect(theme.extension<ShapeTokens>(), profile.shape);
      expect(theme.extension<ElevationTokens>(), profile.elevation);
      // 调色板仍生效
      expect(theme.scaffoldBackgroundColor, AppPalette.ink.background);
    });

    testWidgets('默认 profile 构建的 dark 主题 应 与 AppTheme.dark 等价', (tester) async {
      final built = AppTheme.build(
        const ThemeProfile(palette: AppPalette.aurora),
        Brightness.dark,
      );

      expect(built.colorScheme.primary, AppTheme.dark.colorScheme.primary);
      expect(
        built.scaffoldBackgroundColor,
        AppTheme.dark.scaffoldBackgroundColor,
      );
      expect(built.extension<ShapeTokens>(), ShapeTokens.standard);
      expect(built.extension<ElevationTokens>(), ElevationTokens.standard);
    });
  });
}
