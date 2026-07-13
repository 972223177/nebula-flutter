import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';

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
  testWidgets('非生成态气泡 应 不渲染光标且不持有 ticker',
      (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '历史消息', isGenerating: false)),
    );
    await tester.pumpAndSettle();

    // 内容与气泡正常渲染
    expect(find.byType(MarkdownBody), findsOneWidget);
    // 不应出现光标字形
    expect(_hasCursor(tester), isFalse);
  });

  testWidgets('生成态气泡 应 渲染闪烁光标', (tester) async {
    await tester.pumpWidget(
      _wrap(const AiMessageBubble(content: '正在生成', isGenerating: true)),
    );
    // 推进动画，使闪烁相位越过 0.5 出现光标（半周期 400ms）
    await tester.pump(const Duration(milliseconds: 250));

    expect(_hasCursor(tester), isTrue);
  });
}
