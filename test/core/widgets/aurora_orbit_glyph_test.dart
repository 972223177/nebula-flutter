import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/aurora_orbit_glyph.dart';

Widget _frame({required Widget child}) => MaterialApp(
      theme: AppTheme.dark,
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('AuroraOrbitGlyph 默认尺寸渲染', (tester) async {
    await tester.pumpWidget(
      _frame(
        child: const AuroraOrbitGlyph(
          size: 40,
          indigo: AppColors.seed,
          aurora: AppColors.aurora,
        ),
      ),
    );
    expect(find.byType(AuroraOrbitGlyph), findsOneWidget);
    expect(find.byType(CustomPaint), findsOneWidget);
  });

  testWidgets('AuroraOrbitGlyph 自定义尺寸', (tester) async {
    await tester.pumpWidget(
      _frame(
        child: const AuroraOrbitGlyph(
          size: 80,
          indigo: AppColors.seed,
          aurora: AppColors.aurora,
        ),
      ),
    );
    expect(find.byType(AuroraOrbitGlyph), findsOneWidget);
  });
}
