import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_navigation_bar.dart';

Widget _wrap(Widget child, {ThemeMode themeMode = ThemeMode.dark}) {
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    home: child,
  );
}

/// 构建一组带 [NebulaTabPill] 选中指示符的导航栏 destinations。
List<NavigationDestination> _destinations() => const [
      NavigationDestination(
        icon: Icon(Icons.chat_bubble_outline),
        selectedIcon: NebulaTabPill(icon: Icons.chat_bubble),
        label: '消息',
      ),
      NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: NebulaTabPill(icon: Icons.person),
        label: '我的',
      ),
    ];

void main() {
  group('NebulaNavigationBar 双亮度 + A11Y（A11Y-01）', () {
    for (final themeMode in [ThemeMode.dark, ThemeMode.light]) {
      final label = themeMode == ThemeMode.dark ? 'dark' : 'light';

      testWidgets('$label: 不应抛出且选中 pill 渐变取自 AuroraColors', (
        tester,
      ) async {
        await tester.pumpWidget(
          _wrap(
            NebulaNavigationBar(
              currentIndex: 0,
              onDestinationSelected: (_) {},
              destinations: _destinations(),
            ),
            themeMode: themeMode,
          ),
        );

        // 导航栏 + 选中 pill 均渲染，无异常。
        expect(find.byType(NebulaNavigationBar), findsOneWidget);
        final pill = tester.widget<Container>(
          find.descendant(
            of: find.byType(NebulaTabPill),
            matching: find.byType(Container),
          ),
        );
        // pill 渐变来自对应亮度的 AuroraColors.auroraGradient。
        final expected =
            Theme.of(tester.element(find.byType(NebulaTabPill)))
                .extension<AuroraColors>()
                ?.auroraGradient;
        expect(pill.decoration, isA<BoxDecoration>());
        expect(
          (pill.decoration! as BoxDecoration).gradient,
          equals(expected),
        );
      });
    }

    testWidgets('dark: tap 未选中 destination 触发 onDestinationSelected 回调', (
      tester,
    ) async {
      var selected = 0;
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => NebulaNavigationBar(
              currentIndex: selected,
              onDestinationSelected: (i) => setState(() => selected = i),
              destinations: _destinations(),
            ),
          ),
        ),
      );

      // 初始选中 index 0（消息）；点击 index 1（我的）。
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();

      expect(selected, 1);
    });

    testWidgets('dark: textScaler 1.5x 不溢出', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              bottomNavigationBar: NebulaNavigationBar(
                currentIndex: 0,
                onDestinationSelected: (_) {},
                destinations: _destinations(),
              ),
            ),
          ),
        ),
      );

      // 放大后无 RenderFlex overflow（无 "A RenderFlex overflowed" 断言异常）。
      expect(tester.takeException(), isNull);
    });
  });
}
