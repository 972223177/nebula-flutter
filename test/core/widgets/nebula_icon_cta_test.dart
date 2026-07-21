import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon_cta.dart';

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
    home: Scaffold(
      body: Center(child: mediaQuery),
    ),
  );
}

void main() {
  group('NebulaIconCta 双亮度 A11Y（CTA-02, A11Y-01）', () {
    // ── Active state ──
    testWidgets('dark active — 渲染激活态', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            enabled: true,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byType(NebulaIconCta), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('light active — 渲染激活态', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            enabled: true,
          ),
          themeMode: ThemeMode.light,
        ),
      );

      expect(find.byType(NebulaIconCta), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // ── Disabled state ──
    testWidgets('dark disabled — 渲染禁用态', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            enabled: false,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byType(NebulaIconCta), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('light disabled — 渲染禁用态', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            enabled: false,
          ),
          themeMode: ThemeMode.light,
        ),
      );

      expect(find.byType(NebulaIconCta), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // ── Sending state ──
    testWidgets('dark sending — 渲染发送中', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            isSending: true,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byType(NebulaIconCta), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('light sending — 渲染发送中', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            isSending: true,
          ),
          themeMode: ThemeMode.light,
        ),
      );

      expect(find.byType(NebulaIconCta), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // ── Tooltip ──
    testWidgets('tooltip 渲染', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _noop,
            tooltip: '发送',
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byType(Tooltip), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // ── onTap fires when enabled ──
    testWidgets('onTap 触发（enabled=true）', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: () => tapped = true,
            enabled: true,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      await tester.tap(find.byIcon(Icons.send_rounded));
      expect(tapped, isTrue);
    });

    // ── onTap does NOT fire when sending ──
    testWidgets('onTap 不触发（isSending=true）', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: () => tapped = true,
            isSending: true,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      // 发送中显示 spinner，点按钮容器位置
      await tester.tap(find.byType(NebulaIconCta));
      await tester.pump();
      expect(tapped, isFalse);
    });

    // ── onTap does NOT fire when disabled ──
    testWidgets('onTap 不触发（enabled=false）', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: () => tapped = true,
            enabled: false,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      await tester.tap(find.byType(NebulaIconCta));
      await tester.pump();
      expect(tapped, isFalse);
    });
  });
}
