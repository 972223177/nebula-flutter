import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_logo.dart';

void main() {
  group('NebulaLogo', () {
for (final brightness in [Brightness.light, Brightness.dark]) {
  testWidgets('$brightness 下应渲染且不依赖 AppColors 死令牌', (
    tester,
  ) async {
    // 在 testWidgets 体内解析主题：AppTheme.* 构造会触发 google_fonts 字体加载，
    // 必须在 binding 初始化后进行（顶层求值会抛 Binding not initialized）。
    final theme = brightness == Brightness.dark ? AppTheme.dark : AppTheme.light;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
            home: const Center(child: NebulaLogo()),
          ),
        );
        await tester.pumpAndSettle();

        // 组件渲染成功、无抛错。
        expect(find.byType(NebulaLogo), findsOneWidget);

        // 渐变取自对应亮度的 AuroraColors（而非 AppColors.auroraGradient）。
        final container = tester.widget<Container>(
          find.descendant(
            of: find.byType(NebulaLogo),
            matching: find.byType(Container),
          ),
        );
        final decoration = container.decoration! as BoxDecoration;
        final expected = Theme.of(
          tester.element(find.byType(NebulaLogo)),
        ).extension<AuroraColors>()!;
        expect(decoration.gradient, equals(expected.auroraGradient));
        expect(decoration.boxShadow!.single.color,
            expected.aurora.withValues(alpha: 0.5));
      });
    }

    testWidgets('默认尺寸应为 100×100', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Center(child: NebulaLogo()),
        ),
      );
      await tester.pumpAndSettle();

      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(NebulaLogo),
          matching: find.byType(Container),
        ),
      );
      expect(container.constraints?.maxWidth, 100);
      expect(container.constraints?.maxHeight, 100);
    });

    testWidgets('textScaler 放大 1.5x 不应溢出（A11Y-01）', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: const Scaffold(
              body: Center(child: NebulaLogo()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 固定尺寸 Container 不受 textScaler 影响，不应触发溢出。
      expect(tester.takeException(), isNull);
      expect(find.byType(NebulaLogo), findsOneWidget);
    });
  });
}
