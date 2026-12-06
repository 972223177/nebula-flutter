import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 自定义调色板：仅用于验证 `AppTheme.fromPalette` 的所有换肤取色点都真正
/// 跟随传入的 palette，而不是回落品牌常量。
const AppPalette _custom = AppPalette(
  id: 'test-custom',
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

    testWidgets('dark 主题所有深底取色点应跟随自定义 palette', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.dark, _custom);

      expect(theme.scaffoldBackgroundColor, _custom.seedDeep);
      expect(
        theme.dialogTheme.backgroundColor,
        _custom.seedDeep.withValues(alpha: 0.95),
      );
      expect(
        theme.bottomSheetTheme.backgroundColor,
        _custom.seedDeep.withValues(alpha: 0.95),
      );
      expect(
        theme.drawerTheme.backgroundColor,
        _custom.seedDeep.withValues(alpha: 0.95),
      );
      expect(theme.dialogTheme.barrierColor, _custom.barrierDark);
    });

    testWidgets('AuroraColors 扩展应随自定义 palette 注入', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.dark, _custom);
      final aurora = theme.extension<AuroraColors>();

      expect(aurora, isNotNull);
      expect(aurora!.aurora, _custom.accent);
      expect(aurora.seedDeep, _custom.seedDeep);
      expect(aurora.onDeep, _custom.onDeep);
      expect(aurora.barrier, isNot(_custom.barrierDark),
          reason: 'dark 下 barrier 走 40% 黑 scrim，不复用 barrierDark');
    });

    testWidgets('light 主题应保持 stock M3（深底取色点走 null）', (tester) async {
      final theme = AppTheme.fromPalette(Brightness.light, _custom);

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
