import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

void main() {
  // 用 testWidgets 模式：AppTheme.dark 内部走 google_fonts，普通 test() 下
  // 会抛字体加载异常，testWidgets 下自动降级为系统字体。
  testWidgets('dark IconTheme 家族（appBar / iconButton / bottomNav）',
      (tester) async {
    final ThemeData theme = AppTheme.dark;

    // 全局图标尺寸（iconTheme / primaryIconTheme）统一走 AppIconSize.md
    expect(theme.iconTheme.size, AppIconSize.md);
    expect(theme.primaryIconTheme.size, AppIconSize.md);

    // appBar 图标尺寸 = AppIconSize.lg
    expect(theme.appBarTheme.iconTheme?.size, AppIconSize.lg);
    expect(theme.appBarTheme.actionsIconTheme?.size, AppIconSize.lg);

    // iconButton 默认前景色 = onSurface、图标尺寸 = AppIconSize.lg
    expect(
      theme.iconButtonTheme.style?.foregroundColor?.resolve({}),
      theme.colorScheme.onSurface,
    );
    expect(theme.iconButtonTheme.style?.iconSize?.resolve({}), AppIconSize.lg);

    // 底部导航选中色 = 极光、未选中 = onSurfaceVariant
    expect(
      theme.bottomNavigationBarTheme.selectedItemColor,
      AppPalette.aurora.accent,
    );
    expect(
      theme.bottomNavigationBarTheme.unselectedItemColor,
      theme.colorScheme.onSurfaceVariant,
    );
  });
}
