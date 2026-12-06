import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

void main() {
  group('AppPalette 主题缝', () {
    test('aurora 调色板与 AppColors 单一事实源等价', () {
      expect(AppPalette.aurora.seed, AppColors.seed);
      expect(AppPalette.aurora.accent, AppColors.aurora);
      expect(AppPalette.aurora.onAccent, AppColors.onAurora);
      expect(AppPalette.aurora.seedDeep, AppColors.seedDeep);
      expect(AppPalette.aurora.onDeep, AppColors.onDeep);
      expect(AppPalette.aurora.onDeepMuted, AppColors.onDeepMuted);
      expect(AppPalette.aurora.barrierDark, AppColors.barrierDark);
      expect(AppPalette.aurora.success, AppColors.success);
      expect(AppPalette.aurora.warning, AppColors.warning);
      expect(AppPalette.aurora.info, AppColors.info);
      expect(AppPalette.aurora.danger, AppColors.danger);
    });

    test('aurora.id 为持久化稳定值且已注册', () {
      expect(AppPalette.aurora.id, 'aurora');
      expect(AppPalette.aurora.label, '极光');
      expect(AppPalette.aurora.background, AppColors.background);
      expect(AppPalette.values, contains(AppPalette.aurora));
      expect(AppPalette.values.length, 4);
    });

    test('AuroraColors.fromPalette 与 dark/light 静态等价', () {
      final dark = AuroraColors.fromPalette(AppPalette.aurora, Brightness.dark);
      final light = AuroraColors.fromPalette(AppPalette.aurora, Brightness.light);
      expect(dark.seedDeep, AuroraColors.dark.seedDeep);
      expect(dark.aurora, AuroraColors.dark.aurora);
      expect(light.seedDeep, AuroraColors.light.seedDeep);
      expect(light.onDeep, AuroraColors.light.onDeep);
    });

    // 以下两项构建 AppTheme（触发 google_fonts 字体加载），须置于 testWidgets
    // 内以初始化 Binding（与 app_theme_contrast_test 同约定）。
    testWidgets('fromPalette(dark, aurora) 与既有 AppTheme.dark 像素等价', (
      WidgetTester tester,
    ) async {
      final legacy = AppTheme.dark;
      final built = AppTheme.fromPalette(Brightness.dark, AppPalette.aurora);
      // 本版本 ColorScheme 不外露 seed getter，以从 seed 派生的 primary /
      // tertiary 比对等价性。
      expect(built.colorScheme.primary, legacy.colorScheme.primary);
      expect(built.colorScheme.tertiary, legacy.colorScheme.tertiary);
      expect(built.scaffoldBackgroundColor, legacy.scaffoldBackgroundColor);

      final legacyExt = legacy.extension<AuroraColors>()!;
      final builtExt = built.extension<AuroraColors>()!;
      expect(builtExt.seedDeep, legacyExt.seedDeep);
      expect(builtExt.aurora, legacyExt.aurora);
      expect(builtExt.barrier, legacyExt.barrier);
    });

    testWidgets('fromPalette(light, aurora) 与既有 AppTheme.light 像素等价', (
      WidgetTester tester,
    ) async {
      final legacy = AppTheme.light;
      final built = AppTheme.fromPalette(Brightness.light, AppPalette.aurora);
      expect(built.colorScheme.primary, legacy.colorScheme.primary);
      expect(built.scaffoldBackgroundColor, legacy.scaffoldBackgroundColor);
      expect(
        built.extension<AuroraColors>()!.seedDeep,
        legacy.extension<AuroraColors>()!.seedDeep,
      );
    });
  });
}
