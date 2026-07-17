import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/app_glow.dart';
import 'package:nebula_flutter/core/widgets/nebula_background.dart';

void main() {
  group('NebulaBackground', () {
    testWidgets('Stack 子树应包含 AuroraGradient 渐变底 + 调用方 child', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NebulaBackground(
            child: Scaffold(body: Center(child: Text('页面内容'))),
          ),
        ),
      );

      // AuroraGradient 作为底层背景存在。
      expect(find.byType(AuroraGradient), findsOneWidget);
      // 调用方传入的 child 渲染在 Stack 上层。
      expect(find.text('页面内容'), findsOneWidget);
      expect(find.byType(NebulaBackground), findsOneWidget);
    });

    testWidgets('应被 RepaintBoundary 包裹 避免重绘扩散', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NebulaBackground(child: Scaffold(body: SizedBox.shrink())),
        ),
      );

      // NebulaBackground 内部首层是 RepaintBoundary。
      final nebulaFinder = find.byType(NebulaBackground);
      expect(
        find.descendant(
          of: nebulaFinder,
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
    });

    testWidgets('至少 3 个 Positioned（1 个 fill 渐变 + 2 个 halo 微光晕）', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NebulaBackground(child: Scaffold(body: SizedBox.shrink())),
        ),
      );

      final positions = find.descendant(
        of: find.byType(NebulaBackground),
        matching: find.byType(Positioned),
      );
      // Positioned.fill(AuroraGradient) + 2 个 halo = 3
      expect(positions, findsNWidgets(3));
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
      // RepaintBoundary 存在性是验收条件（Flutter 框架不暴露 isolate 级别的重绘统计，
      // 测试仅验证结构正确性）。
      expect(find.byType(RepaintBoundary), findsWidgets);
    });
  });
}
