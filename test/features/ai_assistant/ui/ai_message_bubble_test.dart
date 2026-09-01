import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/generating_markdown_body.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: child),
      theme: ThemeData.light(),
    );

/// 读取 0-2 号圆点的 Opacity 值（前三个 Opacity widget）。
List<double> _dotOpacities(WidgetTester tester) {
  return tester
      .elementList(find.byType(Opacity))
      .take(3)
      .map((e) => (e.widget as Opacity).opacity)
      .toList();
}

void main() {
  testWidgets('非生成态 应 不挂载 GeneratingMarkdownBody', (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '历史消息', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.byType(GeneratingMarkdownBody), findsNothing);
  });

  testWidgets('PERF-03 content 未变时 MarkdownBody 实例复用（不 re-parse）',
      (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '稳定的历史消息', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    final first = tester.widget<MarkdownBody>(find.byType(MarkdownBody));

    // 父级 rebuild（同 content、同 theme）——如生成态切换触发整页 rebuild。
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '稳定的历史消息', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    final second = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
    expect(identical(first, second), isTrue,
        reason: 'content 未变应复用同一 MarkdownBody 实例，跳过全量重解析');
  });

  testWidgets('PERF-03 content 变化时 MarkdownBody 实例重建', (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '旧内容', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    final first = tester.widget<MarkdownBody>(find.byType(MarkdownBody));

    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '新内容', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    final second = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
    expect(identical(first, second), isFalse,
        reason: 'content 变化应重建 MarkdownBody（重新解析新文本）');
  });

  testWidgets('生成态 应 挂载 GeneratingMarkdownBody 并渲染思考中指示器',
      (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '正在生成', isGenerating: true)),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(GeneratingMarkdownBody), findsOneWidget);
    // 三个圆点至少有一个 opacity > 0（指示器正在工作）
    final ops = _dotOpacities(tester);
    expect(ops, hasLength(3));
    expect(ops.any((o) => o > 0), isTrue);
  });

  testWidgets('复制按钮 应 写剪贴板并弹「已复制」toast', (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: 'AI 回复内容', showActions: true)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('复制'));
    await tester.pump();

    // 复制后弹默认 SnackBar toast。
    expect(find.text('已复制'), findsOneWidget);
  });

  group('GeneratingMarkdownBody', () {
    testWidgets('思考中指示器的三个圆点应交替浮动', (tester) async {
      await tester.pumpWidget(_wrap(GeneratingMarkdownBody(
        content: '生成中',
        styleSheet: MarkdownStyleSheet(),
      )));
      // 推进到 t≈300ms：三个圆点因 stagger 0/0.15/0.30 产生差异
      await tester.pump(const Duration(milliseconds: 300));
      final t0 = _dotOpacities(tester);
      // dot0(stagger=0) 先于 dot2(stagger=0.30) 达到高相位
      expect(t0[0], greaterThan(t0[2]));

      // 推进到 t≈1000ms：相位翻转，dot2 追高
      await tester.pump(const Duration(milliseconds: 700));
      final t1 = _dotOpacities(tester);
      expect(t1[2], greaterThan(t1[0]));
    });

    testWidgets('dispose 应 释放 AnimationController 不泄漏', (tester) async {
      await tester.pumpWidget(_wrap(GeneratingMarkdownBody(
        content: '生成中',
        styleSheet: MarkdownStyleSheet(),
      )));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(() => tester.pumpAndSettle(), returnsNormally);
    });

    testWidgets('PERF-04 滚出视口停动画，滚回恢复（离屏不空转）', (tester) async {
      final scrollCtrl = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView.builder(
              controller: scrollCtrl,
              itemExtent: 100,
              itemCount: 10,
              itemBuilder: (_, i) => i == 0
                  ? GeneratingMarkdownBody(
                      content: '生成中',
                      styleSheet: MarkdownStyleSheet(),
                    )
                  : const SizedBox(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // 在视口内：动画运行中（ticker 激活）。
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      // 滚出视口（第 0 项离开可视区）→ 动画停止。
      scrollCtrl.jumpTo(100);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, 0,
          reason: '离屏后 ticker 应停止，不空转');

      // 滚回视口 → 动画恢复。
      scrollCtrl.jumpTo(0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, greaterThan(0),
          reason: '回到视口后动画应恢复');
    });
  });
}
