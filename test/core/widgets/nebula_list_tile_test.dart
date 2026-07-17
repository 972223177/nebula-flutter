import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';

void main() {
  // Scaffold 内部会自动包一个 Material widget，所以测试中找 NebulaListTile
  // 内部的 Material 必须用 descendant 限定，否则会匹配到 Scaffold 的 Material。
  Material _findInnerMaterial(WidgetTester tester) {
    final finder = find.descendant(
      of: find.byType(NebulaListTile),
      matching: find.byType(Material),
    );
    return tester.widget<Material>(finder);
  }

  BorderRadius _innerRadius(WidgetTester tester) {
    final shape = _findInnerMaterial(tester).shape as RoundedRectangleBorder;
    return shape.borderRadius as BorderRadius;
  }

  group('NebulaListTile 圆角归属', () {
    Widget host({required Widget child}) => MaterialApp(
      home: Scaffold(body: Column(children: [child])),
    );

    testWidgets('firstInGroup=true && lastInGroup=true 四周圆角', (tester) async {
      await tester.pumpWidget(
        host(
          child: const NebulaListTile(
            isFirstInGroup: true,
            isLastInGroup: true,
            title: Text('独立项'),
          ),
        ),
      );

      final r = _innerRadius(tester);
      expect(r.topLeft, const Radius.circular(AppSpacing.radiusMd));
      expect(r.topRight, const Radius.circular(AppSpacing.radiusMd));
      expect(r.bottomLeft, const Radius.circular(AppSpacing.radiusMd));
      expect(r.bottomRight, const Radius.circular(AppSpacing.radiusMd));
    });

    testWidgets('仅 firstInGroup=true 顶部圆角、底部为 0', (tester) async {
      await tester.pumpWidget(
        host(
          child: const NebulaListTile(
            isFirstInGroup: true,
            isLastInGroup: false,
            title: Text('组首项'),
          ),
        ),
      );

      final r = _innerRadius(tester);
      expect(r.topLeft, const Radius.circular(AppSpacing.radiusMd));
      expect(r.bottomLeft, Radius.zero);
      expect(r.bottomRight, Radius.zero);
    });

    testWidgets('仅 lastInGroup=true 顶部为 0、底部圆角', (tester) async {
      await tester.pumpWidget(
        host(
          child: const NebulaListTile(
            isFirstInGroup: false,
            isLastInGroup: true,
            title: Text('组末项'),
          ),
        ),
      );

      final r = _innerRadius(tester);
      expect(r.topLeft, Radius.zero);
      expect(r.bottomLeft, const Radius.circular(AppSpacing.radiusMd));
      expect(r.bottomRight, const Radius.circular(AppSpacing.radiusMd));
    });

    testWidgets('firstInGroup=false && lastInGroup=false 全部为 0', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(child: const NebulaListTile(title: Text('组中间项'))),
      );

      final r = _innerRadius(tester);
      expect(r.topLeft, Radius.zero);
      expect(r.topRight, Radius.zero);
      expect(r.bottomLeft, Radius.zero);
      expect(r.bottomRight, Radius.zero);
    });
  });

  group('NebulaListTile 交互', () {
    testWidgets('onTap 触发 InkWell 涟漪', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NebulaListTile(
              title: const Text('点击'),
              onTap: () => tapped++,
            ),
          ),
        ),
      );

      await tester.tap(find.byType(NebulaListTile));
      await tester.pump();
      expect(tapped, 1);
    });

    testWidgets('enableInkWell=false 时 InkWell 数量与 baseline 相同', (
      tester,
    ) async {
      // ListTile 在 onTap=null 时仍自带 1 个 InkWell（用于 hover/highlight 状态），
      // NebulaListTile.enableInkWell=false 时不再额外添加，对比 onTap=baseline
      // 不增加 InkWell 数量。
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NebulaListTile(enableInkWell: false, title: const Text('静态')),
          ),
        ),
      );
      final staticCount = find.byType(InkWell).evaluate().length;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NebulaListTile(title: const Text('静态'))),
        ),
      );
      final baselineCount = find.byType(InkWell).evaluate().length;

      expect(staticCount, baselineCount);
      expect(find.text('静态'), findsOneWidget);
    });

    testWidgets('borderColor 不为 null 时绘制 1px 描边', (tester) async {
      const color = Color(0x4DFFFFFF); // white @30%
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NebulaListTile(borderColor: color, title: Text('带描边')),
          ),
        ),
      );

      final shape = _findInnerMaterial(tester).shape as RoundedRectangleBorder;
      expect(shape.side.color, color);
      expect(shape.side.width, 1);
    });
  });
}
