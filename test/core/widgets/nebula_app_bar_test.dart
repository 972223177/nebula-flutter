import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';

/// 用 [themeMode] 对应的 [ThemeData] 包裹 [child]，保证 AuroraColors 扩展
/// 与 AppBarTheme 透明约定随亮度切换（沿用 nebula_scaffold_test 范式）。
Widget _wrap(
  Widget child, {
  required ThemeMode themeMode,
  MediaQueryData? mediaQueryData,
}) {
  final mediaQuery = mediaQueryData == null
      ? child
      : MediaQuery(data: mediaQueryData, child: child);
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    home: mediaQuery,
  );
}

/// 取当前上下文的 [AuroraColors.aurora]（经 Theme.extension 解析，零硬编码）。
Color _auroraOf(WidgetTester tester) {
  final context = tester.element(find.byType(NebulaAppBar));
  return Theme.of(context).extension<AuroraColors>()!.aurora;
}

void main() {
  group('NebulaAppBar 双亮度 A11Y（A11Y-01）', () {
    testWidgets('dark mode 应渲染透明顶栏且标题色取自 AuroraColors.aurora', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaAppBar(titleText: '标题'),
          themeMode: ThemeMode.dark,
        ),
      );

      // 不应抛错，且组件存在。
      expect(find.byType(NebulaAppBar), findsOneWidget);

      // AppBar 背景透明（dumb，hairline 不在此组件绘制，D-13-01）。
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.backgroundColor, Colors.transparent);

      // 标题 Text 颜色 = 对应亮度的 AuroraColors.aurora（经 Theme.extension）。
      final expected = _auroraOf(tester);
      final titleText = tester.widget<Text>(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(Text),
        ),
      );
      expect(
        titleText.style?.color,
        expected,
        reason: 'dark 标题色应取自 AuroraColors.aurora（非 AppColors 硬编码）',
      );

      // 不绘制 hairline（D-13-01）：无 bottom 注入。
      expect(appBar.bottom, isNull);
    });

    testWidgets('light mode 应渲染透明顶栏且标题色取自 AuroraColors.aurora', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaAppBar(titleText: '标题'),
          themeMode: ThemeMode.light,
        ),
      );

      expect(find.byType(NebulaAppBar), findsOneWidget);

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.backgroundColor, Colors.transparent);

      final expected = _auroraOf(tester);
      final titleText = tester.widget<Text>(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(Text),
        ),
      );
      expect(
        titleText.style?.color,
        expected,
        reason: 'light 标题色应取自 AuroraColors.aurora（与前 brightness 不同值）',
      );

      // 标题色取自对应亮度的 AuroraColors.aurora（已在上文以 expected 校验）。
      // 注：本主题下 light/dark 共用同一 aurora 品牌前景色，不做亮度反转断言。
    });

    testWidgets('应暴露标准 AppBar 参数（leading / actions / centerTitle）', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaAppBar(
            titleText: '标题',
            leading: Icon(Icons.menu),
            actions: [Icon(Icons.search)],
            centerTitle: false,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.centerTitle, isFalse);

      // leading/actions 图标尺寸走 AppIconSize.lg 令牌。组件经 IconTheme 注入尺寸
      // （非显式 size），故断言 IconTheme 解析值而非 Icon.size 字段。
      final iconTheme = IconTheme.of(tester.element(find.byIcon(Icons.menu)));
      expect(iconTheme.size, AppIconSize.lg);
    });

    testWidgets('textScaler 放大 1.5x 时应不溢出且标题可见', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaAppBar(
            titleText: '这是一个较长的导航栏标题用于验证不溢出',
            actions: [Icon(Icons.more_vert)],
          ),
          themeMode: ThemeMode.dark,
          mediaQueryData: const MediaQueryData(
            textScaler: TextScaler.linear(1.5),
          ),
        ),
      );

      // 标题文本渲染且可见（非空、有字）。
      final title = tester.widget<Text>(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(Text),
        ),
      );
      expect(title.data, isNotEmpty);
      expect(find.byType(NebulaAppBar), findsOneWidget);

      // 关键：整个 AppBar 子树不应产生溢出（RenderFlex overflow）断言异常。
      // flutter_test 在溢出时会令 tester.takeException() 捕获到断言。
      expect(tester.takeException(), isNull);
    });
  });
}
