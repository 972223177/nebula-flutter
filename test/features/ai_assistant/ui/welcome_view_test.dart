import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/ui/widgets/welcome_view.dart';

Widget _wrap(Widget child, {required bool tickerEnabled}) => MaterialApp(
      home: Scaffold(
        body: TickerMode(
          enabled: tickerEnabled,
          child: child,
        ),
      ),
    );

WelcomeView _view() => WelcomeView(
      emoji: '🤖',
      title: 'Nebula 助手',
      subtitle: '我是你的 AI 聊天伙伴',
      questions: const ['今天天气怎么样？'],
      onQuestionTap: (_) {},
    );

void main() {
  group('WelcomeView FloatingEmoji 动画与可见性联动（M7）', () {
    testWidgets('TickerMode 启用时应驱动浮动动画（存在活跃 Ticker）', (tester) async {
      await tester.pumpWidget(_wrap(_view(), tickerEnabled: true));
      await tester.pump();

      // 可见时动画持续运行，SchedulerBinding 仍在持续调度帧。
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets('TickerMode 关闭时应停止动画（无持续调度帧，controller 不空转）',
        (tester) async {
      await tester.pumpWidget(_wrap(_view(), tickerEnabled: false));
      await tester.pump();
      // 冲刷可能残留的过渡帧。
      await tester.pump(const Duration(seconds: 4));

      // 不可见时 controller 已 stop，动画不再调度帧，避免空转。
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('从不可见切回可见应自动恢复动画', (tester) async {
      await tester.pumpWidget(_wrap(_view(), tickerEnabled: false));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(tester.binding.hasScheduledFrame, isFalse);

      // TickerMode 变化会触发 didChangeDependencies 重新评估并 repeat。
      await tester.pumpWidget(_wrap(_view(), tickerEnabled: true));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
    });
  });
}
