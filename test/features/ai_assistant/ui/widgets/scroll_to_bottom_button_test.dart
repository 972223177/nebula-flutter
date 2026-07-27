import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/scroll_to_bottom_button.dart';

/// 验证 reverse 列表下「回到底部」按钮的显隐逻辑：
/// reverse 列表 offset 0 = 视觉底部（最新消息），offset 越大越靠顶部（历史）。
/// 仅当距底部超过阈值（offset 较大）时显示按钮，贴近底部时隐藏。
void main() {
  group('ScrollToBottomButton reverse 列表显隐', () {
    late ScrollController controller;

    setUp(() => controller = ScrollController());
    tearDown(() => controller.dispose());

    Widget build() => MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Stack(
              children: [
                ListView.builder(
                  controller: controller,
                  reverse: true,
                  itemCount: 50,
                  itemBuilder: (_, i) => SizedBox(
                    height: 100,
                    child: Text('item $i'),
                  ),
                ),
                ScrollToBottomButton(
                  controller: controller,
                  onTap: () {},
                ),
              ],
            ),
          ),
        );

    testWidgets('初始在底部 应 按钮隐藏', (tester) async {
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        0.0,
        reason: 'reverse 列表初始位于视觉底部（offset≈0），按钮应隐藏',
      );
    });

    testWidgets('上滑到顶部 应 显示按钮', (tester) async {
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
        reason: '上滑到历史顶部（offset 大）应显示回到底部按钮',
      );
    });

    testWidgets('从顶部回到最新 应 按钮隐藏', (tester) async {
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
      );

      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        0.0,
        reason: '回到视觉底部（offset≈0）按钮应隐藏',
      );
    });
  });
}
