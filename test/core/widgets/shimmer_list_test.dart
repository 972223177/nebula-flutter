import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shimmer/shimmer.dart';

import 'package:nebula_flutter/core/widgets/shimmer_list.dart';

/// 提取 Shimmer 的 gradient colors。
/// shimmer 3.x 不暴露 baseColor/highlightColor 字段，但通过 `gradient` 字段
/// 持有 `LinearGradient`（`Shimmer.fromColors` 构造时包装）。
List<Color>? _shimmerGradientColors(WidgetTester tester) {
  final shimmer = tester.widget<Shimmer>(find.byType(Shimmer));
  final gradient = shimmer.gradient;
  if (gradient is LinearGradient) return gradient.colors;
  return null;
}

void main() {
  group('ShimmerList 极光化色', () {
    testWidgets('ShimmerList 的 gradient colors 派生自 primary', (tester) async {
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

      final scheme = Theme.of(tester.element(find.byType(Shimmer))).colorScheme;
      final colors = _shimmerGradientColors(tester);
      expect(colors, isNotNull);
      // baseColor = primary @ 5%；highlightColor = primary @ 15%
      // Shimmer.fromColors 内部把 colors 包成 [base, base, highlight, base, base]
      // 共 5 个元素，stops 同步 [0, 0.35, 0.5, 0.65, 1.0]。
      expect(colors!.length, 5);
      expect(colors[0], scheme.primary.withValues(alpha: 0.05));
      expect(colors[2], scheme.primary.withValues(alpha: 0.15));
    });

    testWidgets('ShimmerGroupInfo 的 gradient colors 派生自 primary', (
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
          home: const Scaffold(body: ShimmerGroupInfo(memberCount: 3)),
        ),
      );

      final scheme = Theme.of(tester.element(find.byType(Shimmer))).colorScheme;
      final colors = _shimmerGradientColors(tester);
      expect(colors, isNotNull);
      expect(colors![0], scheme.primary.withValues(alpha: 0.05));
      expect(colors[2], scheme.primary.withValues(alpha: 0.15));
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
