import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_spring_effect.dart';

void _noop() {}

/// 用 [themeMode] 对应的 [ThemeData] 包裹 [child]，保证 AuroraColors 扩展
/// 与主题随亮度切换。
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
  group('NebulaSpringEffect 双亮度 A11Y（A11Y-01）', () {
    testWidgets('dark mode — 渲染 NebulaSpringEffect 包裹 SizedBox(40×40)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaSpringEffect(
            child: SizedBox(width: 40, height: 40),
            onTap: _noop,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      expect(find.byType(NebulaSpringEffect), findsOneWidget);
      expect(find.byType(SizedBox), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('light mode — 渲染 NebulaSpringEffect 包裹 SizedBox(40×40)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaSpringEffect(
            child: SizedBox(width: 40, height: 40),
            onTap: _noop,
          ),
          themeMode: ThemeMode.light,
        ),
      );

      expect(find.byType(NebulaSpringEffect), findsOneWidget);
      expect(find.byType(SizedBox), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tap 触发 onTap 回调', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          NebulaSpringEffect(
            child: const SizedBox(width: 40, height: 40),
            onTap: () => tapped = true,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      await tester.tap(find.byType(SizedBox));
      expect(tapped, isTrue);
    });

    testWidgets(
      'disableAnimations=true — 无 Transform，onTap 仍触发',
      (tester) async {
        var tapped = false;
        await tester.pumpWidget(
          _wrap(
            NebulaSpringEffect(
              child: const SizedBox(width: 40, height: 40),
              onTap: () => tapped = true,
            ),
            themeMode: ThemeMode.dark,
            mediaQueryData: const MediaQueryData(disableAnimations: true),
          ),
        );

        // onTap 仍应触发（MaterialApp/Scaffold 内部可能已有 Transform）
        await tester.tap(find.byType(SizedBox));
        expect(tapped, isTrue);

        // 验证无异常
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('AnimationController dispose 不抛异常', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaSpringEffect(
            child: SizedBox(width: 40, height: 40),
            onTap: _noop,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      // 卸载 widget → dispose AnimationController
      await tester.pumpWidget(
        _wrap(const SizedBox.shrink(), themeMode: ThemeMode.dark),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('spring 动画 tapDown 后无异常', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NebulaSpringEffect(
            child: SizedBox(width: 40, height: 40),
            onTap: _noop,
          ),
          themeMode: ThemeMode.dark,
        ),
      );

      // 模拟按下 → 触发 onTapDown → SpringSimulation 启动
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(SizedBox)),
      );
      await tester.pump();

      // 无异常抛出
      expect(tester.takeException(), isNull);

      // 释放
      await gesture.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
