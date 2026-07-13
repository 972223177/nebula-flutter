import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/generating_markdown_body.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: child),
      theme: ThemeData.light(),
    );

/// 扫描渲染出的文本 widget，判断光标字形 ▌ 是否出现。
bool _hasCursor(WidgetTester tester) {
  bool scanText(String? data, InlineSpan? span) {
    if (data?.contains('▌') ?? false) return true;
    if (span?.toPlainText().contains('▌') ?? false) return true;
    return false;
  }

  for (final e in tester.elementList(find.byType(SelectableText))) {
    final w = e.widget as SelectableText;
    if (scanText(w.data, w.textSpan)) return true;
  }
  for (final e in tester.elementList(find.byType(RichText))) {
    final w = e.widget as RichText;
    if (scanText(null, w.text)) return true;
  }
  for (final e in tester.elementList(find.byType(Text))) {
    final w = e.widget as Text;
    if (scanText(w.data, w.textSpan)) return true;
  }
  return false;
}

void main() {
  testWidgets('非生成态气泡 应 不渲染光标且不挂载 GeneratingMarkdownBody',
      (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '历史消息', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    // 内容与气泡正常渲染
    expect(find.byType(MarkdownBody), findsOneWidget);
    // 不应出现光标字形
    expect(_hasCursor(tester), isFalse);
    // 光标组件不应被挂载
    expect(find.byType(GeneratingMarkdownBody), findsNothing);
  });

  testWidgets('生成态气泡 应 挂载 GeneratingMarkdownBody 并渲染闪烁光标',
      (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '正在生成', isGenerating: true)),
    );
    // 推进动画，使闪烁相位越过 0.5 出现光标（半周期 400ms）
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(GeneratingMarkdownBody), findsOneWidget);
    expect(_hasCursor(tester), isTrue);
  });

  group('GeneratingMarkdownBody', () {
    /// 从渲染树查找光标的 Opacity widget。
    double _cursorOpacity(WidgetTester tester) {
      final opacity = tester.elementList(find.byType(Opacity)).last.widget as Opacity;
      return opacity.opacity;
    }

    testWidgets('应 在可见相位显示光标、翻转后隐藏', (tester) async {
      await tester.pumpWidget(_wrap(GeneratingMarkdownBody(
        content: '生成中',
        styleSheet: MarkdownStyleSheet(),
      )));

      // 初始相位 value=0 → 光标隐藏（opacity=0，但文本始终存在占据宽度）
      await tester.pump();
      expect(_cursorOpacity(tester), 0.0);

      // 推进越过 0.5 → 光标可见（opacity=1）
      await tester.pump(const Duration(milliseconds: 250));
      expect(_cursorOpacity(tester), 1.0);

      // 推进到反向低相位（value 再次 < 0.5）→ 光标隐藏
      await tester.pump(const Duration(milliseconds: 500));
      expect(_cursorOpacity(tester), 0.0);
    });

    testWidgets('dispose 应 释放 AnimationController 不泄漏', (tester) async {
      await tester.pumpWidget(_wrap(GeneratingMarkdownBody(
        content: '生成中',
        styleSheet: MarkdownStyleSheet(),
      )));
      await tester.pump(const Duration(milliseconds: 100));
      // 卸载组件，验证无 Ticker 残留（pumpAndSettle 会抛异常若有泄漏）
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
