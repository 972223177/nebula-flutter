import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';

void main() {
  testWidgets('dark CardTheme 满 alpha + outlineVariant 描边', (tester) async {
    final ThemeData theme = AppTheme.dark;
    final CardThemeData cardTheme = theme.cardTheme;

    // 满 alpha surfaceContainer（去 P1 半透明 trick）
    expect(cardTheme.color, theme.colorScheme.surfaceContainer);
    expect(cardTheme.color?.a, 1.0);

    // 1px outlineVariant @ 0.3 描边
    final RoundedRectangleBorder shape =
        cardTheme.shape as RoundedRectangleBorder;
    expect(
      shape.side.color,
      theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
    );
    expect(cardTheme.margin, isNotNull);
  });
}
