import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_opacity.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_group.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';

/// 暗/浅主题 + 固定手机视口包裹，统一给组件一个真实的 Theme 上下文。
Widget _frame({required Widget child, required ThemeData theme}) => MaterialApp(
      theme: theme,
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: child),
    );

/// 标记型子项，用于验证 [NebulaGroup.builder] 的惰性构建（虚拟化）。
class _Marker extends StatelessWidget {
  final int index;
  const _Marker(this.index);

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 56, child: Text('marker $index'));
}

void main() {
  group('NebulaGroup', () {
    testWidgets('children 重载渲染 3 个 tile', (tester) async {
      await tester.pumpWidget(
        _frame(
          theme: AppTheme.dark,
          child: const NebulaGroup(
            children: [
              NebulaListTile(title: Text('a')),
              NebulaListTile(title: Text('b')),
              NebulaListTile(title: Text('c')),
            ],
          ),
        ),
      );
      expect(find.byType(NebulaGroup), findsOneWidget);
      expect(find.byType(NebulaListTile), findsNWidgets(3));
    });

    testWidgets('builder 重载内部为惰性 ListView 且只构建可视区',
        (tester) async {
      await tester.pumpWidget(
        _frame(
          theme: AppTheme.dark,
          child: SizedBox(
            height: 200,
            child: NebulaGroup.builder(
              itemCount: 1000,
              itemBuilder: (context, i) => _Marker(i),
            ),
          ),
        ),
      );
      // 内部确为 ListView（虚拟化），而非 Column。
      expect(
        find.descendant(
          of: find.byType(NebulaGroup),
          matching: find.byType(ListView),
        ),
        findsOneWidget,
      );
      // 仅可视区 + 少量缓冲被构建，远小于总数（验证虚拟化）。
      final builtCount = tester.widgetList(find.byType(_Marker)).length;
      expect(builtCount, greaterThan(0));
      expect(builtCount, lessThan(1000));
      // 软分组背景外观不变（背景色+圆角现在在 Material 上）。
      final materials = find.descendant(
        of: find.byType(NebulaGroup),
        matching: find.byType(Material),
      );
      // 取第 1 个 Material（NebulaGroup 自身的 Material，非子级 NebulaListTile 的）。
      final material = tester.widget<Material>(materials.at(0));
      expect(
        (material.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(AppSpacing.radiusMd),
      );
    });

    testWidgets('背景色与圆角固定为 surfaceContainerLow@0.4 + radiusMd',
        (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      await tester.pumpWidget(
        _frame(
          theme: AppTheme.dark,
          child: const NebulaGroup(
            children: [NebulaListTile(title: Text('x'))],
          ),
        ),
      );
      final materials = find.descendant(
        of: find.byType(NebulaGroup),
        matching: find.byType(Material),
      );
      // 取第 1 个 Material（NebulaGroup 自身的 Material，非子级 NebulaListTile 的）。
      final material = tester.widget<Material>(materials.at(0));
      expect(
        material.color,
        scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim),
      );
      expect(
        (material.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(AppSpacing.radiusMd),
      );
    });

    // A11Y-01：light / dark 下渲染均不抛异常。
    // NebulaGroup 只消费 colorScheme 令牌，不依赖 AuroraColors 扩展，
    // 因此即使未注入扩展也能安全渲染。
    testWidgets('A11Y-01 light 下渲染不抛异常', (tester) async {
      await tester.pumpWidget(
        _frame(
          theme: AppTheme.light,
          child: const NebulaGroup(
            children: [NebulaListTile(title: Text('x'))],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('A11Y-01 dark 下渲染不抛异常', (tester) async {
      await tester.pumpWidget(
        _frame(
          theme: AppTheme.dark,
          child: const NebulaGroup(
            children: [NebulaListTile(title: Text('x'))],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
