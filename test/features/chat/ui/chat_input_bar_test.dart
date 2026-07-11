import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/chat/ui/chat_input_bar.dart';

/// 构造输入栏。
Widget _build({
  bool aiAvailable = false,
  VoidCallback? onAiTap,
  VoidCallback? onAiUnavailableTap,
}) =>
    MaterialApp(
      home: Scaffold(
        body: ChatInputBar(
          onSend: (_) {},
          aiAvailable: aiAvailable,
          onAiTap: onAiTap,
          onAiUnavailableTap: onAiUnavailableTap,
        ),
      ),
    );

void main() {
  group('AI 图标（断层 A 双向引导）', () {
    testWidgets('AI 可用 → tooltip 为「AI 建议」且点击触发 onAiTap',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _build(aiAvailable: true, onAiTap: () => tapped = true),
      );
      expect(find.byTooltip('AI 建议'), findsOneWidget);

      await tester.tap(find.byTooltip('AI 建议'));
      expect(tapped, isTrue);
    });

    testWidgets('AI 不可用 → tooltip 为「需先下载聊天模型」且点击触发 onAiUnavailableTap',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _build(aiAvailable: false, onAiUnavailableTap: () => tapped = true),
      );
      expect(find.byTooltip('需先下载聊天模型'), findsOneWidget);

      await tester.tap(find.byTooltip('需先下载聊天模型'));
      expect(tapped, isTrue);
    });

    testWidgets('AI 不可用且无回调 → 图标不渲染', (tester) async {
      await tester.pumpWidget(_build(aiAvailable: false));
      // 无任何 AI 回调时整个 AI 图标不渲染。
      expect(find.byTooltip('需先下载聊天模型'), findsNothing);
      expect(find.byTooltip('AI 建议'), findsNothing);
    });
  });
}
