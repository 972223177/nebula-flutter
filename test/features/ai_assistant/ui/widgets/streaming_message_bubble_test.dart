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

  // CR-04 reveal（2026-09-01）：bulk 一次性到达（local 判别式路径，无逐 chunk
  // 流式）时，UI 本地模拟打字机——按 50ms×12 字符逐段 reveal。
  testWidgets('bulk 一次性到达 → 逐段 reveal 模拟打字机', (tester) async {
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
    // 60 字符，远超 bulk 阈值（40）——模拟 local 判别式整段一次性到达。
    final longText = List.filled(60, '字').join();

    notifier.set(longText);
    await tester.pump(); // 触发 rebuild，注册节流 timer
    await tester.pump(const Duration(milliseconds: 60)); // flush：判定 bulk，启动 reveal

    // reveal 进行中：每 50ms 推进 12 字符（tick1 → 12，tick2 → 24 …）。
    await tester.pump(const Duration(milliseconds: 50));
    expect(_bubbleContent(tester), longText.substring(0, 12),
        reason: 'reveal tick 1 应显示前 12 字符（打字机逐步出现）');
    await tester.pump(const Duration(milliseconds: 50));
    expect(_bubbleContent(tester), longText.substring(0, 24),
        reason: 'reveal tick 2 应推进到 24 字符');
    await tester.pump(const Duration(milliseconds: 50));
    expect(_bubbleContent(tester), longText.substring(0, 36),
        reason: 'reveal tick 3 应推进到 36 字符');

    // 追平后：全部显示且 reveal 停止。
    await tester.pump(const Duration(milliseconds: 5000));
    expect(_bubbleContent(tester), longText,
        reason: 'reveal 结束应显示完整文本');
  });

  // CR-04：流式增量（cloud 逐 chunk）不触发 reveal——每次小增量直接显示。
  testWidgets('流式小增量 → 直接显示（不触发 reveal，兼容 cloud 打字机）',
      (tester) async {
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

    notifier.set('你'); // 1 字符增量 ≤ 阈值
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60)); // flush：追平
    expect(_bubbleContent(tester), '你');

    notifier.set('你好，今天天气不错'); // 后续流式增量
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_bubbleContent(tester), '你好，今天天气不错',
        reason: '流式小增量应直接显示，不做本地 reveal');
  });

  // CR-04：reveal 中途 provider 清空（生成结束/取消）→ 立即追平清空。
  testWidgets('reveal 中途 partialText 清空 → 立即追平空文本', (tester) async {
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
    final longText = List.filled(60, '字').join();

    notifier.set(longText);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60)); // bulk reveal 启动
    await tester.pump(const Duration(milliseconds: 50)); // reveal tick 1：12 字符
    expect(_bubbleContent(tester), longText.substring(0, 12));

    // 生成结束/取消：partialText 清空 → flush 追平空（不再残留半截）。
    notifier.set('');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_bubbleContent(tester), isEmpty,
        reason: 'reveal 中清空应立即追平为空文本');
  });
}
