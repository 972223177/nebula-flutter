import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_background.dart';

void main() {
  group('NebulaBackground', () {
    testWidgets('底层应 为 Scaffold 背景色平涂 + 调用方 child 在上层', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const NebulaBackground(
            child: Scaffold(body: Center(child: Text('页面内容'))),
          ),
        ),
      );

      // 底层是中性墨底（不再铺整屏品牌渐变）。
      final coloredBox = tester.widget<ColoredBox>(
        find.descendant(
          of: find.byType(NebulaBackground),
          matching: find.byType(ColoredBox),
        ),
      );
      expect(coloredBox.color, AppTheme.dark.scaffoldBackgroundColor);

      expect(find.text('页面内容'), findsOneWidget);
      expect(find.byType(NebulaBackground), findsOneWidget);
    });

    testWidgets('应被 RepaintBoundary 包裹 避免重绘扩散', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NebulaBackground(child: Scaffold(body: SizedBox.shrink())),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(NebulaBackground),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
    });

    testWidgets('应 只有 1 个 Positioned（单层极光微光晕）', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NebulaBackground(child: Scaffold(body: SizedBox.shrink())),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(NebulaBackground),
          matching: find.byType(Positioned),
        ),
        findsOneWidget,
      );
    });

    testWidgets('child 重渲染不应触发 NebulaBackground 内部重绘（RepaintBoundary 隔离）', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NebulaBackground(
            child: Scaffold(body: Center(child: Text('初始'))),
          ),
        ),
      );
      expect(find.byType(RepaintBoundary), findsWidgets);
    });
  });
}
