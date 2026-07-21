import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

void main() {
  testWidgets('dark CardTheme 满 alpha + outlineVariant 描边', (tester) async {
    final ThemeData theme = AppTheme.dark;
    final CardThemeData cardTheme = theme.cardTheme;

    // 全栈级派生（2026-07-22）：暗色下 Card 容器底色走 auroraColors.onDeep@0.08
    // （与 sectionBg 派生同源但略亮，作为「浮起卡片」层次感）；
    // light 保持 M3 stock surfaceContainer。本测试只验暗色路径。
    final auroraColors = theme.extension<AuroraColors>()!;
    expect(cardTheme.color, auroraColors.onDeep.withValues(alpha: 0.08));
    expect(cardTheme.color?.a, 0.08);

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
