import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

void main() {
  testWidgets('dark navigationBarTheme 选中态 = 极光 / transparent indicator',
      (tester) async {
    final ThemeData theme = AppTheme.dark;

    final IconThemeData? selected =
        theme.navigationBarTheme.iconTheme?.resolve({WidgetState.selected});
    expect(selected?.color, AppPalette.aurora.accent);
    expect(selected?.size, AppIconSize.lg);

    final IconThemeData? unselected =
        theme.navigationBarTheme.iconTheme?.resolve({});
    expect(unselected?.color, theme.colorScheme.onSurfaceVariant);

    expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
  });

  testWidgets('light navigationBarTheme 选中态 = onSurface', (tester) async {
    final ThemeData theme = AppTheme.light;
    final IconThemeData? selected =
        theme.navigationBarTheme.iconTheme?.resolve({WidgetState.selected});
    expect(selected?.color, theme.colorScheme.onSurface);
  });
}
