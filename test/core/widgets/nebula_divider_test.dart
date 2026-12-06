import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_divider.dart';

LinearGradient _dividerGradient(WidgetTester tester) =>
    (tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration
            as BoxDecoration)
        .gradient! as LinearGradient;

void main() {
  group('NebulaDivider', () {
    testWidgets('默认 1dp 高度 + 16dp left padding，无扩展时渲染不崩', (tester) async {
      // 裸 MaterialApp 不注册 AuroraColors 扩展：验证扩展缺失时的回落分支
      // 可用（历史实现把 Gradient 强转 List<Color>，该分支会抛 _TypeError）。
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: NebulaDivider())),
      );

      // NebulaDivider 渲染为 Padding > SizedBox > DecoratedBox
      final padding = tester.widget<Padding>(find.byType(Padding));
      expect(padding.padding, const EdgeInsets.only(left: 16));

      // SizedBox 高度 = 1dp
      final sizedBox = tester.widget<SizedBox>(find.byType(SizedBox));
      expect(sizedBox.height, 1);

      expect(_dividerGradient(tester).colors, isNotEmpty);
      expect(tester.takeException(), isNull);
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
      expect(_dividerGradient(tester).colors, customColors);
    });

    testWidgets('暗色主题下默认色应取 AuroraColors.auroraGradientColors', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: NebulaDivider()),
        ),
      );

      expect(
        _dividerGradient(tester).colors,
        AuroraColors.dark.auroraGradientColors,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('浅色主题下默认色应取 AuroraColors.auroraGradientColors', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: NebulaDivider()),
        ),
      );

      expect(
        _dividerGradient(tester).colors,
        AuroraColors.light.auroraGradientColors,
      );
      expect(tester.takeException(), isNull);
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
