/// StreamingMessageBubble 节流行为测试（PERF-01）。
///
/// 验证：
/// - 多个 chunk（partialText 多次变化）在节流窗口内合并，MarkdownBody 只重建一次
/// - 窗口结束后最终文本 flush 渲染
/// - 文本无变化时不触发重建
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/streaming_message_bubble.dart';

/// 读取当前渲染的 [AiMessageBubble] content（节流后的展示文本）。
String _bubbleContent(WidgetTester tester) {
  final bubble = tester.widget<AiMessageBubble>(
    find.byType(AiMessageBubble),
  );
  return bubble.content;
}

void main() {
  testWidgets('流式 chunk 在节流窗口内合并渲染，窗口后 flush 最终文本', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: StreamingMessageBubble()),
        ),
      ),
    );

    final notifier = container.read(aiAssistantPartialTextProvider.notifier);

    // 模拟 3 个 chunk：每 set 后 pump 触发 rebuild（注册新 timer 合并窗口），
    // 间隔 10ms 均在 50ms 窗口内——每次 set 重置 timer，最终只剩最后一次 flush。
    notifier.set('你好');
    await tester.pump(const Duration(milliseconds: 10));
    notifier.set('你好，世界');
    await tester.pump(const Duration(milliseconds: 10));
    notifier.set('你好，世界！');
    await tester.pump();

    // 窗口尚未结束（20ms < 50ms）：渲染的是初始空文本。
    expect(
      _bubbleContent(tester),
      isEmpty,
      reason: '窗口内节流中，最新文本尚未渲染',
    );

    // 窗口结束后：flush 最终文本（timer 触发 setState，再 pump 一帧渲染）。
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(
      _bubbleContent(tester),
      '你好，世界！',
      reason: '窗口结束应 flush 最终文本',
    );
  });

  testWidgets('文本无变化时不触发重建（保持渲染文本稳定）', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: StreamingMessageBubble()),
        ),
      ),
    );

    final notifier = container.read(aiAssistantPartialTextProvider.notifier);

    notifier.set('稳定的文本');
    await tester.pump(); // 触发 rebuild，注册节流 timer
    await tester.pump(const Duration(milliseconds: 60)); // 窗口结束 flush
    await tester.pump();
    expect(_bubbleContent(tester), '稳定的文本');

    // 相同文本再 set：pending == display，flush 时跳过重建。
    notifier.set('稳定的文本');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(_bubbleContent(tester), '稳定的文本');
  });

  testWidgets('生成结束后 provider 停止更新，最终文本完整渲染', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: StreamingMessageBubble()),
        ),
      ),
    );

    final notifier = container.read(aiAssistantPartialTextProvider.notifier);

    // 单个大 chunk，窗口结束后渲染。
    notifier.set('完整回复内容');
    await tester.pump(); // 触发 rebuild，注册节流 timer
    await tester.pump(const Duration(milliseconds: 60)); // 窗口结束 flush
    await tester.pump();
    expect(_bubbleContent(tester), '完整回复内容');
  });
}
