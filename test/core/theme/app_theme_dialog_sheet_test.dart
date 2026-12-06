import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

/// 渲染弹窗（dialogTheme / bottomSheetTheme 的实际 widget），断言
/// DialogThemeData / BottomSheetThemeData 的 backgroundColor。
///
/// 方案：用 Builder 包一层获取当前 DialogTheme/BottomSheetTheme，
/// 直接断言 `Theme.of(context).dialogTheme.backgroundColor`。
Widget _probeDialogTheme(ThemeData theme) {
  return MaterialApp(
    theme: theme,
    home: Builder(
      builder: (context) {
        // 通过 Theme.of 取当前 dialogTheme 并展示在 Text 里，测试再读 Text 值。
        final color = Theme.of(context).dialogTheme.backgroundColor;
        return Scaffold(
          body: Text(color == null ? 'null' : color.toARGB32().toString()),
        );
      },
    ),
  );
}

void main() {
  group('AppTheme 弹窗底色（plan PR1A 后续修复）', () {
    testWidgets(
      'dark mode DialogTheme.backgroundColor 应 seedDeep @ 95% alpha',
      (tester) async {
        await tester.pumpWidget(_probeDialogTheme(AppTheme.dark));

        // 通过 Theme.of(context).dialogTheme.backgroundColor 反查。
        final expected = AppPalette.aurora.seedDeep.withValues(alpha: 0.95);

        final ctx = tester.element(find.byType(Scaffold));
        final actual = Theme.of(ctx).dialogTheme.backgroundColor;
        expect(actual, expected);
      },
    );

    testWidgets(
      'light mode DialogTheme.backgroundColor 应 走 null（stock M3 surfaceContainerHigh）',
      (tester) async {
        await tester.pumpWidget(_probeDialogTheme(AppTheme.light));

        final ctx = tester.element(find.byType(Scaffold));
        final actual = Theme.of(ctx).dialogTheme.backgroundColor;
        expect(
          actual,
          isNull,
          reason: 'light 模式走 stock M3，弹窗底色由 AlertDialog 默认提供',
        );
      },
    );

    testWidgets(
      'dark mode BottomSheetTheme.backgroundColor 应 seedDeep @ 95% alpha',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: Builder(
              builder: (context) {
                final color = Theme.of(
                  context,
                ).bottomSheetTheme.backgroundColor;
                return Scaffold(body: Text(color == null ? 'null' : 'set'));
              },
            ),
          ),
        );

        final ctx = tester.element(find.byType(Scaffold));
        final actual = Theme.of(ctx).bottomSheetTheme.backgroundColor;
        expect(actual, AppPalette.aurora.seedDeep.withValues(alpha: 0.95));
      },
    );

    testWidgets('light mode BottomSheetTheme.backgroundColor 应 走 null', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) {
              final color = Theme.of(context).bottomSheetTheme.backgroundColor;
              return Scaffold(body: Text(color == null ? 'null' : 'set'));
            },
          ),
        ),
      );

      final ctx = tester.element(find.byType(Scaffold));
      final actual = Theme.of(ctx).bottomSheetTheme.backgroundColor;
      expect(actual, isNull);
    });

    testWidgets('dark 弹窗实际渲染：backgroundColor 生效', (tester) async {
      // 用 showDialog 实际触发 AlertDialog，断言 Dialog 背景色符合预期。
      int? captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    await showDialog<void>(
                      context: context,
                      builder: (_) => AlertDialog(
                        content: Builder(
                          builder: (ctx) {
                            captured = Theme.of(
                              ctx,
                            ).dialogTheme.backgroundColor?.toARGB32();
                            return const SizedBox.shrink();
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final expectedArgb = AppPalette.aurora.seedDeep
          .withValues(alpha: 0.95)
          .toARGB32();
      expect(captured, expectedArgb);
    });
  });
}
