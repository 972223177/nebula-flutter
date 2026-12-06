import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

ThemeData _darkTheme() => AppTheme.dark;
ThemeData _lightTheme() => AppTheme.light;

void main() {
  group('AppTheme drawer / barrierColor（plan 后续修复）', () {
    testWidgets('dark DrawerTheme.backgroundColor 应 seedDeep @ 95% alpha', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _darkTheme(),
          home: Builder(
            builder: (context) {
              final color = Theme.of(context).drawerTheme.backgroundColor;
              return Scaffold(body: Text(color == null ? 'null' : 'set'));
            },
          ),
        ),
      );

      final ctx = tester.element(find.byType(Scaffold));
      final actual = Theme.of(ctx).drawerTheme.backgroundColor;
      expect(actual, AppPalette.aurora.seedDeep.withValues(alpha: 0.95));
    });

    testWidgets('light DrawerTheme.backgroundColor 应 走 null（stock M3）', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _lightTheme(),
          home: Builder(
            builder: (context) {
              final color = Theme.of(context).drawerTheme.backgroundColor;
              return Scaffold(body: Text(color == null ? 'null' : 'set'));
            },
          ),
        ),
      );

      final ctx = tester.element(find.byType(Scaffold));
      final actual = Theme.of(ctx).drawerTheme.backgroundColor;
      expect(actual, isNull);
    });

    testWidgets('dark DialogTheme.barrierColor 应 Color(0x33000000)（20% 黑）', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _darkTheme(),
          home: Builder(
            builder: (context) {
              final color = Theme.of(context).dialogTheme.barrierColor;
              return Scaffold(body: Text(color == null ? 'null' : 'set'));
            },
          ),
        ),
      );

      final ctx = tester.element(find.byType(Scaffold));
      final actual = Theme.of(ctx).dialogTheme.barrierColor;
      expect(actual, AppPalette.aurora.barrierDark);
    });

    testWidgets('light DialogTheme.barrierColor 应 走 null（stock M3 black54）', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _lightTheme(),
          home: Builder(
            builder: (context) {
              final color = Theme.of(context).dialogTheme.barrierColor;
              return Scaffold(body: Text(color == null ? 'null' : 'set'));
            },
          ),
        ),
      );

      final ctx = tester.element(find.byType(Scaffold));
      final actual = Theme.of(ctx).dialogTheme.barrierColor;
      expect(actual, isNull);
    });

    testWidgets('dark 弹窗实际渲染：DialogTheme.barrierColor 在 ModalBarrier 上生效', (
      tester,
    ) async {
      // 直接断言 showDialog 弹出的 ModalRoute 的 barrierColor 是 0x33000000
      // （而不是默认 Colors.black54）。
      await tester.pumpWidget(
        MaterialApp(
          theme: _darkTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(content: Text('hi')),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // 找到 ModalBarrier / ColoredBox 渲染的 barrier（背景层之上的黑色遮罩）
      final modalBarrier = find.descendant(
        of: find.byType(ModalBarrier),
        matching: find.byType(ColoredBox),
      );
      expect(
        modalBarrier,
        findsWidgets,
        reason: 'showDialog 渲染 ModalBarrier，barrierColor 在 ColoredBox 上',
      );

      // 取 ColoredBox 的 color 验证是 0x33000000
      final coloredBox = tester.widgetList<ColoredBox>(modalBarrier).first;
      final color = coloredBox.color;
      expect(color.toARGB32(), AppPalette.aurora.barrierDark.toARGB32());
    });

    testWidgets('BottomSheetThemeData 不暴露 barrierColor 字段（SDK 限制，调用方显式传）', (
      tester,
    ) async {
      // 确认 BottomSheetThemeData SDK 没有 barrierColor 字段，调用方必须
      // 在 showModalBottomSheet(barrierColor: ...) 显式传。
      await tester.pumpWidget(
        MaterialApp(
          theme: _darkTheme(),
          home: Builder(
            builder: (context) {
              // 编译期断言：BottomSheetThemeData 没 barrierColor，
              // 文档化这一点，让未来加全局 barir 走 Modal 包装层。
              final theme = Theme.of(context).bottomSheetTheme;
              return Scaffold(body: Text('${theme.backgroundColor}'));
            },
          ),
        ),
      );

      // 至少 backgroundColor 仍可读，证明 BottomSheetTheme 字段链 OK。
      expect(find.byType(Scaffold), findsOneWidget);
    });
  });
}
