import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shimmer/shimmer.dart';

import 'package:nebula_flutter/core/widgets/shimmer_list.dart';

void main() {
  group('骨架屏静态化（性能根因回归）', () {
    testWidgets('ShimmerList 不再引入 shimmer 动画层（无每帧 SaveLayer 开销）', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5B5BD6),
              brightness: Brightness.dark,
            ),
          ),
          home: Scaffold(
            body: ShimmerList(
              itemCount: 3,
              builder: (_) => const SizedBox(height: 50),
            ),
          ),
        ),
      );

      // 性能根因回归：生产代码已静态化，不渲染 shimmer 动画层
      // （原 Shimmer.fromColors 每帧 SaveLayer + alwaysNeedsCompositing
      //   强制全屏离屏合成，是所有异步页面跳转/加载卡顿的根因之一）。
      expect(find.byType(Shimmer), findsNothing);
      expect(find.byType(ListView), findsOneWidget);
    });

    testWidgets('ShimmerGroupInfo 骨架块颜色派生自 primary', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5B5BD6),
              brightness: Brightness.dark,
            ),
          ),
          home: const Scaffold(body: ShimmerGroupInfo(memberCount: 3)),
        ),
      );

      final scheme = Theme.of(tester.element(find.byType(ListView))).colorScheme;
      // 头部名称条(width 160 × height 18)走 primary @ 8% 极光派生
      final nameBars = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (c) =>
                c.constraints?.maxWidth == 160 &&
                c.constraints?.maxHeight == 18,
          )
          .toList();
      expect(nameBars, isNotEmpty);
      expect(nameBars.first.color, scheme.primary.withValues(alpha: 0.08));
    });
  });

  group('骨架项组件结构', () {
    testWidgets('ShimmerConversationTile 渲染为 NebulaListTile（无 Card）', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ShimmerConversationTile())),
      );

      expect(find.byType(Card), findsNothing);
    });

    testWidgets('ShimmerFriendRequestTile 渲染为 NebulaListTile（无 Card）', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ShimmerFriendRequestTile())),
      );

      expect(find.byType(Card), findsNothing);
    });
  });
}
