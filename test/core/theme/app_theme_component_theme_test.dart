import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

void main() {
  testWidgets('dark ComponentTheme 补齐（tabBar / tooltip / popupMenu / textSelection / splash）',
      (tester) async {
    final ThemeData theme = AppTheme.dark;
    final ColorScheme scheme = theme.colorScheme;

    // tabBar 强调色 = 极光
    expect(theme.tabBarTheme.indicatorColor, AppColors.aurora);
    expect(theme.tabBarTheme.labelColor, scheme.onSurface);
    expect(theme.tabBarTheme.unselectedLabelColor, scheme.onSurfaceVariant);

    // tooltip 暗色底 = surfaceContainerHighest
    expect(
      (theme.tooltipTheme.decoration as BoxDecoration?)?.color,
      scheme.surfaceContainerHighest,
    );

    // popupMenu 暗色底 = surfaceContainerHighest
    expect(theme.popupMenuTheme.color, scheme.surfaceContainerHighest);

    // textSelection 光标 / 手柄 = 极光
    expect(theme.textSelectionTheme.cursorColor, AppColors.aurora);
    expect(theme.textSelectionTheme.selectionHandleColor, AppColors.aurora);

    // splash 涟漪 + 高亮 = 极光 @ 12%
    expect(theme.splashFactory, InkRipple.splashFactory);
    expect(theme.highlightColor, AppColors.aurora.withValues(alpha: 0.12));
  });
}
