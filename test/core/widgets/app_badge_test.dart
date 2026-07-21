import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/app_badge.dart';

void main() {
  // AppBadge 内部读 colorScheme，需 binding 初始化（google_fonts 在
  // testWidgets 模式下自动 mock HTTP 失败 + 降级为系统字体）。
  group('AppBadge.count 数字胶囊', () {
    testWidgets('count=0 应 不渲染（无 SizedBox.shrink 占位）',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AppBadge.count(0)),
        ),
      );
      expect(find.byType(Text), findsNothing,
          reason: 'count=0 不应渲染 Text');
      expect(find.byType(Container), findsNothing,
          reason: 'count=0 不应渲染 Container 背景');
    });

    testWidgets('count=3 应 渲染 primary 背景 + 数字 + glow',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AppBadge.count(3)),
        ),
      );
      expect(find.text('3'), findsOneWidget);

      final container = tester.widget<Container>(find.byType(Container));
      final decoration = container.decoration as BoxDecoration;
      // primary 实色底
      expect(decoration.color, AppTheme.dark.colorScheme.primary);
      // 12dp 圆角（AppSpacing.md = 12）
      expect(decoration.borderRadius, BorderRadius.circular(12));
      // glow
      expect(decoration.boxShadow, isNotNull);
      expect(decoration.boxShadow!.length, 1);
    });

    testWidgets('count=150 应 渲染 99+ 截断', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AppBadge.count(150)),
        ),
      );
      expect(find.text('99+'), findsOneWidget,
          reason: 'count >= 99 应 截断显示为「99+」');
    });

    testWidgets('数字胶囊 文本 样式 应 onPrimary labelSmall bold',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AppBadge.count(5)),
        ),
      );
      final text = tester.widget<Text>(find.text('5'));
      expect(text.style?.color, AppTheme.dark.colorScheme.onPrimary);
      expect(text.style?.fontWeight, FontWeight.bold);
    });
  });

  group('AppBadge.dot 红点', () {
    testWidgets('AppBadge.dot() 无 child 应 渲染 6×6 圆点', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AppBadge.dot()),
        ),
      );
      final dotContainer = tester.widget<Container>(
        find.byType(Container),
      );
      expect(dotContainer.constraints?.maxWidth, 6);
      expect(dotContainer.constraints?.maxHeight, 6);
      final deco = dotContainer.decoration as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect(deco.color, AppTheme.dark.colorScheme.error);
    });

    testWidgets('AppBadge.dot(child:) 应 Stack 在 child 右上角',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: AppBadge.dot(child: Icon(Icons.menu)),
          ),
        ),
      );
      // 用 descendant 限定在 AppBadge 内部，避免 Scaffold/Material 自身的
      // Stack 干扰（实测 Scaffold 内部会渲染额外 Stack(alignment: centerRight)）。
      expect(
        find.descendant(
          of: find.byType(AppBadge),
          matching: find.byType(Stack),
        ),
        findsOneWidget,
        reason: 'AppBadge.dot(child:) 内部应仅有一个 Stack',
      );
      expect(find.byIcon(Icons.menu), findsOneWidget);
      // 圆点通过 Positioned 定位（同样限定在 AppBadge 内部）
      expect(
        find.descendant(
          of: find.byType(AppBadge),
          matching: find.byType(Positioned),
        ),
        findsOneWidget,
      );
    });
  });

  group('AppBadge 视觉一致性', () {
    testWidgets('count 模式在 light/dark mode 都能正常渲染',
        (tester) async {
      // 防止「count=0 不渲染」逻辑在某些 bright path 下失效
      // （如 light mode colorScheme error = Color(0xFFBA1A1A) 等）。
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(body: AppBadge.count(7)),
          ),
        );
        expect(find.text('7'), findsOneWidget,
            reason: 'theme=${theme.brightness} 应 渲染 7');
      }
    });

    testWidgets('colorOverride 可覆盖默认 primary', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: AppBadge.count(3, colorOverride: Colors.green),
          ),
        ),
      );
      final container = tester.widget<Container>(find.byType(Container));
      final deco = container.decoration as BoxDecoration;
      expect(deco.color, Colors.green);
    });
  });
}
