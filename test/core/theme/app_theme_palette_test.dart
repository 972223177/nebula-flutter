import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 自定义调色板：仅用于验证 `AppTheme.fromPalette` 的所有换肤取色点都真正
/// 跟随传入的 palette，而不是回落品牌常量（与内置 4 套色板正交）。
const AppPalette _custom = AppPalette(
  id: 'test-custom',
  label: '测试色',
  background: Color(0xFF0A0B0D),
  seed: Color(0xFF3A6EA5),
  accent: Color(0xFFB07A3C),
  onAccent: Color(0xFF1A1206),
  seedDeep: Color(0xFF101418),
  onDeep: Color(0xFFF2F4F6),
  onDeepMuted: Color(0xB3F2F4F6),
  barrierDark: Color(0x33000000),
  success: Color(0xFF3DDC84),
  warning: Color(0xFFFFB74D),
  info: Color(0xFF4FC3F7),
  danger: Color(0xFFF0656A),
);

void main() {
  group('AppPalette 注册表', () {
    test('应 注册 4 套色板（aurora + 3 套低饱和）', () {
      expect(AppPalette.values.length, 4);
      expect(
        AppPalette.values.map((p) => p.id),
        containsAll(<String>['aurora', 'graphite', 'ink', 'moss']),
      );
    });

    test('所有色板应 共享同一中性墨底 background', () {
      for (final palette in AppPalette.values) {
        expect(
          palette.background,
          AppColors.background,
          reason:
              '${palette.id} 的 background 必须共享 AppColors.background'
              '（换肤不换底，否则启动链跳变）',
        );
      }
    });

    test('id / label 应 唯一且非空', () {
      final ids = AppPalette.values.map((p) => p.id).toSet();
      final labels = AppPalette.values.map((p) => p.label).toSet();
      expect(ids.length, AppPalette.values.length);
      expect(labels.length, AppPalette.values.length);
      expect(ids.any((id) => id.isEmpty), isFalse);
      expect(labels.any((label) => label.isEmpty), isFalse);
    });

    test('byId 命中已注册色板、未知 id 返回 null', () {
      expect(AppPalette.byId('graphite'), AppPalette.graphite);
      expect(AppPalette.byId('nope'), isNull);
      expect(AppPalette.byId(''), isNull);
    });
  });

  group('AppTheme.fromPalette 换肤取色点', () {
    testWidgets('dark 主题所有 accent 取色点应跟随自定义 palette', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.dark, _custom);

      expect(theme.bottomNavigationBarTheme.selectedItemColor, _custom.accent);
      expect(
        theme.navigationBarTheme.iconTheme
            ?.resolve({WidgetState.selected})
            ?.color,
        _custom.accent,
      );
      expect(theme.tabBarTheme.indicatorColor, _custom.accent);
      expect(theme.textSelectionTheme.cursorColor, _custom.accent);
      expect(theme.textSelectionTheme.selectionHandleColor, _custom.accent);
      expect(theme.highlightColor, _custom.accent.withValues(alpha: 0.12));
    });

    testWidgets('dark 主题背景 / 面板底色应取共享 background', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.dark, _custom);

      expect(theme.scaffoldBackgroundColor, _custom.background);
      expect(
        theme.dialogTheme.backgroundColor,
        _custom.background.withValues(alpha: 0.95),
      );
      expect(
        theme.bottomSheetTheme.backgroundColor,
        _custom.background.withValues(alpha: 0.95),
      );
      expect(
        theme.drawerTheme.backgroundColor,
        _custom.background.withValues(alpha: 0.95),
      );
      expect(theme.dialogTheme.barrierColor, _custom.barrierDark);
    });

    testWidgets('默认 palette 的 scaffold 背景应 为中性墨底（非品牌深紫）', (
      tester,
    ) async {
      final theme = AppTheme.dark;

      expect(theme.scaffoldBackgroundColor, AppColors.background);
      expect(theme.scaffoldBackgroundColor, isNot(AppColors.seedDeep));
    });

    testWidgets('AuroraColors 扩展应随自定义 palette 注入', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.dark, _custom);
      final aurora = theme.extension<AuroraColors>();

      expect(aurora, isNotNull);
      expect(aurora!.aurora, _custom.accent);
      expect(aurora.seedDeep, _custom.seedDeep);
      expect(aurora.onDeep, _custom.onDeep);
      expect(
        aurora.barrier,
        isNot(_custom.barrierDark),
        reason: 'dark 下 barrier 走 40% 黑 scrim，不复用 barrierDark',
      );
    });

    testWidgets('light 主题应保持 stock M3（深底取色点走 null）', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.light, _custom);

      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
      expect(theme.dialogTheme.backgroundColor, isNull);
      expect(theme.bottomSheetTheme.backgroundColor, isNull);
      expect(theme.drawerTheme.backgroundColor, isNull);
      expect(theme.dialogTheme.barrierColor, isNull);
      expect(theme.bottomNavigationBarTheme.backgroundColor,
          theme.colorScheme.surface);
    });

    testWidgets('默认 palette 与 AppTheme.dark 等价', (tester) async {
      final a = AppTheme.fromPalette(Brightness.dark);
      final b = AppTheme.dark;

      expect(a.colorScheme.primary, b.colorScheme.primary);
      expect(a.scaffoldBackgroundColor, b.scaffoldBackgroundColor);
      expect(a.dialogTheme.backgroundColor, b.dialogTheme.backgroundColor);
    });
  });
}
