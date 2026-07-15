import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/widgets/top_banner_widget.dart';

/// `WidgetTester.pumpAndSettle` 默认 10min，足够覆盖弹性入场 420ms。
///
/// TopBanner 自身已经是 Positioned（Overlay 场景），host 仅需提供 Stack 上下文。
Widget _hostBanner(Widget child) => MaterialApp(
      home: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [child],
        ),
      ),
    );

void main() {
  group('TopBanner', () {
    testWidgets('点击关闭按钮 应触发 onDismiss', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        _hostBanner(
          TopBanner(
            message: '操作成功',
            type: BannerType.success,
            icon: Icons.check_circle_outline,
            duration: const Duration(seconds: 30),
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      // 等弹性入场稳定。
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.close));
      // SlideTransition reverse 320ms，等待完成。
      await tester.pumpAndSettle();

      expect(dismissed, isTrue);
    });

    testWidgets('向上拖拽超过阈值 应触发 onDismiss', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        _hostBanner(
          TopBanner(
            message: '上滑关闭我',
            type: BannerType.info,
            icon: Icons.info_outline,
            duration: const Duration(seconds: 30),
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bannerRect = tester.getRect(find.byType(TopBanner));
      final start = bannerRect.center;
      // 起点偏下，向上拖 120px（> threshold=45）。
      final end = Offset(start.dx, start.dy - 120);

      final gesture = await tester.startGesture(start);
      // 多次插值模拟拖拽（单帧 primaryDelta 太大会被 clamp 到 maxDragOffset=240）。
      final steps = 8;
      final dx = (end.dx - start.dx) / steps;
      final dy = (end.dy - start.dy) / steps;
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(Offset(dx, dy));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(dismissed, isTrue);
    });

    testWidgets('向上小幅度拖拽后抬手 应回弹且不触发 onDismiss', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        _hostBanner(
          TopBanner(
            message: '短滑不应关闭',
            type: BannerType.info,
            icon: Icons.info_outline,
            duration: const Duration(seconds: 30),
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bannerRect = tester.getRect(find.byType(TopBanner));
      final start = bannerRect.center;
      // 只拖 30px，低于 45px 阈值。
      final gesture = await tester.startGesture(start);
      final steps = 4;
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(const Offset(0, -8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      // Banner 应该仍在（find 命中），dismissed 没触发。
      expect(find.byType(TopBanner), findsOneWidget);
      expect(dismissed, isFalse);
    });

    testWidgets('向下拖拽 应被忽略', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        _hostBanner(
          TopBanner(
            message: '下拖无效',
            type: BannerType.info,
            icon: Icons.info_outline,
            duration: const Duration(seconds: 30),
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bannerRect = tester.getRect(find.byType(TopBanner));
      final start = bannerRect.center;
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.byType(TopBanner), findsOneWidget);
      expect(dismissed, isFalse);
    });

    testWidgets('自动 duration 到期 应触发 onDismiss', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        _hostBanner(
          TopBanner(
            message: '自动关闭',
            type: BannerType.info,
            icon: Icons.info_outline,
            // 故意设得短于入场动画 420ms，验证「等入场完成再启动 Timer」分支。
            duration: const Duration(milliseconds: 200),
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      // 等入场 forward(420ms) 完成 → 启动 200ms Timer。
      await tester.pumpAndSettle();
      // 推进 200ms → Timer 触发 → _autoDismiss → reverse(320ms)。
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await tester.idle();

      expect(dismissed, isTrue);
    });
  });
}