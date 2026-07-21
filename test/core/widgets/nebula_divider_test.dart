import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_divider.dart';

void main() {
  group('NebulaDivider', () {
    testWidgets('默认 1dp 高度 + 16dp left padding + auroraGradient', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: NebulaDivider())),
      );

      // NebulaDivider 渲染为 Padding > SizedBox > DecoratedBox
      final padding = tester.widget<Padding>(find.byType(Padding));
      expect(padding.padding, const EdgeInsets.only(left: 16));

      // SizedBox 高度 = 1dp
      final sizedBox = tester.widget<SizedBox>(find.byType(SizedBox));
      expect(sizedBox.height, 1);

      // DecoratedBox 内嵌 LinearGradient(colors: auroraGradient)
      final decoratedBox = tester.widget<DecoratedBox>(
        find.byType(DecoratedBox),
      );
      final gradient =
          (decoratedBox.decoration as BoxDecoration).gradient as LinearGradient;
      expect(gradient.colors, AppColors.auroraGradient);
    });

    testWidgets('应 可定制 height / padding / colors', (tester) async {
      const customColors = [Colors.red, Colors.blue];
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NebulaDivider(
              height: 2,
              padding: EdgeInsets.symmetric(horizontal: 32),
              colors: customColors,
            ),
          ),
        ),
      );

      final padding = tester.widget<Padding>(find.byType(Padding));
      expect(padding.padding, const EdgeInsets.symmetric(horizontal: 32));

      final sizedBox = tester.widget<SizedBox>(find.byType(SizedBox));
      expect(sizedBox.height, 2);

      final gradient =
          (tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration
                      as BoxDecoration)
                  .gradient
              as LinearGradient;
      expect(gradient.colors, customColors);
    });

    testWidgets('auroraGradient 极光色应 至少出现一次', (tester) async {
      // 用于回归测试：auroraGradient 包含 5B5BD6 (主品牌色)、7B5CF0 (亮紫)、
      // 00B8A9 (极光青绿) 三色。验证 NebulaDivider 至少使用其中之一。
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: NebulaDivider())),
      );

      final gradient =
          (tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration
                      as BoxDecoration)
                  .gradient
              as LinearGradient;

      final hasAuroraSeed = gradient.colors.contains(const Color(0xFF5B5BD6));
      final hasAuroraGlow = gradient.colors.contains(const Color(0xFF7B5CF0));
      final hasAuroraTeal = gradient.colors.contains(const Color(0xFF00B8A9));
      expect(
        hasAuroraSeed || hasAuroraGlow || hasAuroraTeal,
        isTrue,
        reason: 'NebulaDivider 默认渐变应含 auroraGradient 至少一种色',
      );
    });
  });

  group('NebulaDivider 在 ListView.separated 中', () {
    testWidgets('ListView.separated 应用 NebulaDivider 作为 separator', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView.separated(
              itemCount: 3,
              separatorBuilder: (_, _) => const NebulaDivider(),
              itemBuilder: (_, i) => ListTile(title: Text('item $i')),
            ),
          ),
        ),
      );

      // 3 个 item 之间应有 2 个 NebulaDivider
      expect(find.byType(NebulaDivider), findsNWidgets(2));
    });
  });
}
