import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_input_variant.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

void main() {
  // AppTheme._build 内部 AppTypography.build() 走 google_fonts，
  // testWidgets 模式下 google_fonts 内部已 catch 异常 + 降级为系统字体，
  // 与 app_theme_chip_test 行为一致。
  group('AppInputVariant 工厂（plan PR2 ③）', () {
    testWidgets('dark mode AppTheme → authDark(scheme) 应 filled:false + UnderlineInputBorder',
        (tester) async {
      final darkTheme = AppTheme.dark;
      final scheme = darkTheme.colorScheme;
      final variant = AppInputVariant.authDark(scheme);

      expect(variant.filled, isFalse,
          reason: 'auth 暗色变体应不填充，让 Logo / 极光背景透出');
      expect(variant.fillColor, Colors.transparent);

      // border / enabledBorder / focusedBorder 都应是 UnderlineInputBorder
      expect(variant.border, isA<UnderlineInputBorder>());
      expect(variant.enabledBorder, isA<UnderlineInputBorder>());
      expect(variant.focusedBorder, isA<UnderlineInputBorder>());

      // focusedBorder 用 primary 2dp（主品牌色贯穿）
      final focused = variant.focusedBorder! as UnderlineInputBorder;
      expect(focused.borderSide.color, scheme.primary);
      expect(focused.borderSide.width, 2);
    });

    testWidgets('dark mode authDark 的 labelStyle 应 onSurface @ 70%、floating 应 primary',
        (tester) async {
      final darkTheme = AppTheme.dark;
      final scheme = darkTheme.colorScheme;
      final variant = AppInputVariant.authDark(scheme);

      expect(variant.labelStyle?.color,
          scheme.onSurface.withValues(alpha: 0.7));
      expect(variant.floatingLabelStyle?.color, scheme.primary,
          reason: 'floating label 与 focusedBorder underline 同源，'
              '保持「主品牌色贯穿」视觉一致性');
    });

    testWidgets('dark mode authDark 的 contentPadding 应 horizontal:0, vertical:lg*2',
        (tester) async {
      final darkTheme = AppTheme.dark;
      final variant = AppInputVariant.authDark(darkTheme.colorScheme);

      // 下划线场景：水平不留白（underline 紧贴边缘），垂直保留 16dp。
      // 注：EdgeInsetsGeometry.horizontal/vertical 是 left+right/top+bottom 之和，
      // 对称场景下 (vertical: 16) → vertical getter == 32.0。
      final padding = variant.contentPadding!;
      expect(padding.horizontal, 0);
      expect(padding.vertical, 32.0,
          reason: 'EdgeInsetsGeometry.vertical = top+bottom，对称 16dp × 2 = 32');
    });

    testWidgets('forBrightness(dark theme) 应 返回非 null authDark',
        (tester) async {
      final darkTheme = AppTheme.dark;
      final variant = AppInputVariant.forBrightness(darkTheme);
      expect(variant, isNotNull,
          reason: 'dark mode 应切换到 authDark 变体');
      expect(variant!.filled, isFalse);
    });

    testWidgets('forBrightness(light theme) 应 返回 null（不注入，沿用基线）',
        (tester) async {
      final lightTheme = AppTheme.light;
      final variant = AppInputVariant.forBrightness(lightTheme);
      expect(variant, isNull,
          reason: 'light 模式保留 stock M3 filled 模式，'
              'auth 页面不感知差异');
    });
  });

  group('AppInputVariant 注入端到端（暗色 LoginPage 路径）', () {
    testWidgets(
        'dark mode Theme 经 forBrightness + copyWith 注入后 '
        'Theme.of(context).inputDecorationTheme.filled 应为 false',
        (tester) async {
      // 模拟 login_page.dart:78-83 的同款注入逻辑（暗色下 authDark 注入）。
      final darkTheme = AppTheme.dark;
      final variant = AppInputVariant.forBrightness(darkTheme);
      expect(variant, isNotNull);

      // 把注入后的 Theme 喂给 _ProbeTheme，在 widget 树里读 Theme.of(...).
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: _ProbeTheme(
            theme: darkTheme.copyWith(inputDecorationTheme: variant),
          ),
        ),
      );

      // _ProbeTheme 在 widget 树内通过 Text 渲染 filled 值，便于 finder 断言。
      expect(find.text('filled=false'), findsOneWidget);
    });

    testWidgets(
        'light mode Theme 经 forBrightness(null) 不注入 '
        '应保留 AppTheme.light 的 inputDecorationTheme.filled=true',
        (tester) async {
      // 模拟 light 模式：forBrightness 返回 null → 不 copyWith，沿用基线。
      final lightTheme = AppTheme.light;
      final variant = AppInputVariant.forBrightness(lightTheme);
      expect(variant, isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.light,
          home: _ProbeTheme(theme: lightTheme),
        ),
      );

      // 基线是 filled=true（app_theme.dart:102）
      expect(find.text('filled=true'), findsOneWidget);
    });
  });
}

/// 内部探针 widget：在 widget 树内读取 Theme.of(context).inputDecorationTheme.filled，
/// 并把布尔值渲染成 Text（方便 finder 断言），不引入新字段。
class _ProbeTheme extends StatelessWidget {
  const _ProbeTheme({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: theme,
      child: Scaffold(
        body: Builder(
          builder: (context) {
            final filled = Theme.of(context).inputDecorationTheme.filled;
            return Text('filled=$filled');
          },
        ),
      ),
    );
  }
}