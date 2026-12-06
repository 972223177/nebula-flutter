import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';

/// 构建 [NebulaAvatar] 双亮度测试载体。
Widget _wrap(Widget child, {ThemeMode themeMode = ThemeMode.dark}) => MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      home: Center(child: child),
    );

void main() {
  group('NebulaAvatar 双亮度 + presence + A11Y（A11Y-01）', () {
    for (final themeMode in [ThemeMode.dark, ThemeMode.light]) {
      final label = themeMode == ThemeMode.dark ? 'dark' : 'light';

      testWidgets('$label: 渲染且不依赖 AppColors 死令牌', (tester) async {
        await tester.pumpWidget(
          _wrap(
            const NebulaAvatar(radius: 26, initials: 'A'),
            themeMode: themeMode,
          ),
        );
        await tester.pumpAndSettle();

        // 组件渲染成功、无抛错。
        expect(find.byType(NebulaAvatar), findsOneWidget);

        // P3 去装饰化：头像不再外发光（列表里一排发光圆点过于「AI 味」），
        // 层次改由底色 / presence 点表达。此处断言外层容器仍为圆形且无阴影。
        final outer = tester.widget<Container>(
          find.descendant(
            of: find.byType(NebulaAvatar),
            matching: find.byType(Container),
          ).first,
        );
        final deco = outer.decoration! as BoxDecoration;
        expect(deco.shape, equals(BoxShape.circle));
        expect(deco.boxShadow, isNull);
      });

      testWidgets('$label: 头像 glow 包 RepaintBoundary（PERF-09 静态 layer 隔离）',
          (tester) async {
        await tester.pumpWidget(
          _wrap(
            const NebulaAvatar(radius: 26, initials: 'A'),
            themeMode: themeMode,
          ),
        );
        await tester.pumpAndSettle();

        // 头像 glow（Container + boxShadow）应被 RepaintBoundary 包裹——
        // 列表滚动时 layer 缓存复用，不每帧重绘 GPU 模糊。
        final glowContainer = find.descendant(
          of: find.byType(NebulaAvatar),
          matching: find.byType(Container),
        );
        final boundary = find.ancestor(
          of: glowContainer.first,
          matching: find.byType(RepaintBoundary),
        );
        expect(boundary, findsWidgets,
            reason: 'glow 容器应位于 RepaintBoundary 内（PERF-09）');
      });

      testWidgets('$label: presence 在线点颜色取自 AuroraColors.presence token', (
        tester,
      ) async {
        await tester.pumpWidget(
          _wrap(
            const NebulaAvatar(radius: 26, initials: 'A', presence: true),
            themeMode: themeMode,
          ),
        );
        await tester.pumpAndSettle();

        // 在线点渲染，颜色来自对应亮度的 AuroraColors.presence（非硬编码）。
        final dot = tester.widget<Container>(
          find.descendant(
            of: find.byType(NebulaPresenceDot),
            matching: find.byType(Container),
          ),
        );
        final expected = Theme.of(
          tester.element(find.byType(NebulaAvatar)),
        ).extension<AuroraColors>()!.presence;
        expect((dot.decoration! as BoxDecoration).color, equals(expected));
      });
    }

    testWidgets('presence: false 时不渲染在线点', (tester) async {
      await tester.pumpWidget(
        _wrap(const NebulaAvatar(radius: 26, initials: 'A')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NebulaPresenceDot), findsNothing);
    });

    testWidgets('textScaler 放大 1.5x 不应溢出（A11Y-01）', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: Center(
                child: NebulaAvatar(
                  radius: 26,
                  initials: 'AB',
                  presence: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 头像 + 在线点放大后无 RenderFlex overflow 断言异常。
      expect(tester.takeException(), isNull);
      expect(find.byType(NebulaAvatar), findsOneWidget);
    });
  });
}
