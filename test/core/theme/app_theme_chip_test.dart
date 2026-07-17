import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';

void main() {
  // 用 testWidgets 模式（自动初始化 binding + mock HTTP），
  // AppTheme._build 内部 AppTypography.build() 走 google_fonts，
  // 在普通 test() 模式下 HTTP 400 抛错，testWidgets 下 google_fonts 内部
  // 已 catch 异常 + 降级为系统字体，与 app_theme_dialog_sheet_test 行为一致。
  group('AppTheme chipTheme（plan PR2 ②）', () {
    testWidgets('dark mode chipTheme.selectedColor 应 primary @ 15% alpha',
        (tester) async {
      // 暗色极光：选中态用 primary 半透明底（与「极光光晕」同源），
      // 强化「主品牌色贯穿」视觉语汇。
      final theme = AppTheme.dark;
      final scheme = theme.colorScheme;
      final expected = scheme.primary.withValues(alpha: 0.15);
      expect(theme.chipTheme.selectedColor, expected);
    });

    testWidgets('dark mode chipTheme.shape.side 应 outlineVariant @ 30%',
        (tester) async {
      // 暗色下 chip 描边 1dp，与 Card 描边/列表 hairline 同源，
      // 维持「暗色描边代替硬投影」视觉一致性。
      final theme = AppTheme.dark;
      final scheme = theme.colorScheme;
      final side = theme.chipTheme.shape?.side;
      expect(side, isNotNull);
      expect(side!.color, scheme.outlineVariant.withValues(alpha: 0.3));
    });

    testWidgets('dark mode chipTheme.checkmarkColor 应 primary（可见性）',
        (tester) async {
      // 选中态勾选图标用主色，与 selectedColor @ 15% 半透明底形成对比，
      // 避免「底色 + 勾选同色」看不清选中状态。
      final theme = AppTheme.dark;
      expect(theme.chipTheme.checkmarkColor, theme.colorScheme.primary);
    });

    testWidgets('light mode chipTheme.selectedColor 应 null（stock M3）',
        (tester) async {
      // light 模式保留 stock M3，由 FilterChip 默认 color 提供选中反馈。
      final theme = AppTheme.light;
      expect(theme.chipTheme.selectedColor, isNull);
    });

    testWidgets('light mode chipTheme.shape.side 应 BorderSide.none',
        (tester) async {
      // light 模式无描边（BorderSide.none），与 M3 默认 chip 视觉一致。
      // BorderSide.none 的 color 是 Color(0xFF000000) 而非 transparent，
      // 由 style: BorderStyle.none 决定视觉不显示。
      final theme = AppTheme.light;
      final side = theme.chipTheme.shape?.side;
      expect(side, isNotNull);
      expect(side!.style, BorderStyle.none);
    });
  });
}
