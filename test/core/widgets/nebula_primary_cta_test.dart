import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_primary_cta.dart';

void _noop() {}

/// 用 [themeMode] 对应的 [ThemeData] 包裹 [child]。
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

void main() {
  group('NebulaPrimaryCta 双亮度 A11Y（CTA-01, A11Y-01）', () {
    testWidgets('dark mode — 渲染 36×36 CTA', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaPrimaryCta(onTap: _noop),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byType(NebulaPrimaryCta), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);

      // 验证 Container 尺寸为 36×36
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(NebulaPrimaryCta),
          matching: find.byType(Container),
        ),
      );
      expect(container.constraints?.maxWidth, 36);
      expect(container.constraints?.maxHeight, 36);

      expect(tester.takeException(), isNull);
    });

    testWidgets('light mode — 渲染 NebulaPrimaryCta', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaPrimaryCta(onTap: _noop),
          themeMode: ThemeMode.light,
        ),
      );

      expect(find.byType(NebulaPrimaryCta), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tap 触发 onTap 一次且仅一次', (tester) async {
      var tapCount = 0;
      await tester.pumpWidget(
        _wrap(
          NebulaPrimaryCta(onTap: () => tapCount++),
          themeMode: ThemeMode.dark,
        ),
      );

      await tester.tap(find.byType(NebulaPrimaryCta));
      expect(tapCount, equals(1));
    });

    testWidgets('reduced-motion 下 tap 触发一次', (tester) async {
      var tapCount = 0;
      await tester.pumpWidget(
        _wrap(
          NebulaPrimaryCta(onTap: () => tapCount++),
          themeMode: ThemeMode.dark,
          mediaQueryData: const MediaQueryData(
            disableAnimations: true,
          ),
        ),
      );

      await tester.tap(find.byType(NebulaPrimaryCta));
      expect(tapCount, equals(1));
    });

    testWidgets('包含 Semantics(button:true, label:新建)', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaPrimaryCta(onTap: _noop),
          themeMode: ThemeMode.dark,
        ),
      );

      // 验证语义标签
      expect(
        find.bySemanticsLabel('新建'),
        findsOneWidget,
      );
    });
  });
}
