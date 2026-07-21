import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_segmented.dart';

/// 自包含主题化包装（无业务依赖）。
Widget _wrap(Widget child, {ThemeMode themeMode = ThemeMode.dark}) {
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    home: Scaffold(body: child),
  );
}

/// 构造一组测试分段（含一个 disabled 段以覆盖 b1 语义降级）。
List<({String value, String label, bool enabled})> _tabs({
  bool secondEnabled = true,
}) =>
    [
      (value: 'a', label: '建议', enabled: true),
      (value: 'b', label: '润色', enabled: secondEnabled),
    ];

void main() {
  group('NebulaSegmented 双亮度 + A11Y（A11Y-01 / D-13-04）', () {
    for (final themeMode in [ThemeMode.dark, ThemeMode.light]) {
      final label = themeMode == ThemeMode.dark ? 'dark' : 'light';

      testWidgets('$label: 不应抛出且选中浅填充取自 colorScheme', (
        tester,
      ) async {
        await tester.pumpWidget(
          _wrap(
            NebulaSegmented<String>(
              tabs: _tabs(),
              selected: 'a',
              onChanged: (_) {},
            ),
            themeMode: themeMode,
          ),
        );

        expect(find.byType(NebulaSegmented<String>), findsOneWidget);

        final scheme =
            Theme.of(tester.element(find.byType(NebulaSegmented<String>)))
                .colorScheme;

        // 选中段（建议）背景 = secondaryContainer（克制浅填充，非 aurora）。
        // 仅「选中」的 _SegmentTab 的 Material.color 为 secondaryContainer，其余
        // 段为 null；用「颜色谓词」唯一锁定，避免祖先 Material 多匹配致 Too many。
        final selectedMaterial = tester.widget<Material>(
          find.byWidgetPredicate(
            (w) => w is Material && w.color == scheme.secondaryContainer,
            description: '选中段 Material(secondaryContainer)',
          ),
        );
        expect(selectedMaterial.color, equals(scheme.secondaryContainer));

        // 整行直角：外层 Container 圆角为 zero。
        final container = tester.widget<Container>(
          find.descendant(
            of: find.byType(NebulaSegmented<String>),
            matching: find.byType(Container),
          ).first,
        );
        expect(
          (container.decoration! as BoxDecoration).borderRadius,
          BorderRadius.zero,
        );
      });
    }

    testWidgets('disabled 段：可见但不可点（b1 语义降级）', (tester) async {
      var changed = '';
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => NebulaSegmented<String>(
              tabs: _tabs(secondEnabled: false),
              selected: 'a',
              onChanged: (v) => setState(() => changed = v),
            ),
          ),
        ),
      );

      // disabled 段「润色」文字可见渲染。
      expect(find.text('润色'), findsOneWidget);

      // 点击 disabled 段不触发 onChanged（可见但不可点）。
      await tester.tap(find.text('润色'));
      await tester.pumpAndSettle();
      expect(changed, isEmpty);

      // 点击 enabled 段「建议」触发 onChanged。
      await tester.tap(find.text('建议'));
      await tester.pumpAndSettle();
      expect(changed, 'a');
    });

    testWidgets('dark: textScaler 1.5x 不溢出', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: NebulaSegmented<String>(
              tabs: _tabs(),
              selected: 'a',
              onChanged: (_) {},
            ),
          ),
        ),
      );

      // 放大后无 RenderFlex overflow（无 "A RenderFlex overflowed" 断言异常）。
      expect(tester.takeException(), isNull);
    });
  });
}
