/// UserMessageBubble 复制能力测试（2026-09-01）：己方文本可复制，
/// 复制入口为内嵌于气泡右上角的小号 icon（无「复制」标签文案，
/// 区别于 AI 气泡的按钮组），点击后写剪贴板 + 弹「已复制」toast。
///
/// 注意：widget test 无引擎，`Clipboard` 的 platform channel 不会自动响应，
/// 必须先 mock `SystemChannels.platform`，否则 `await Clipboard.getData`
/// 永不完成导致测试挂起。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/user_message_bubble.dart';

void main() {
  late Map<String, String> mockClipboard;

  setUp(() {
    mockClipboard = {};
  });

  testWidgets('用户气泡 应 渲染文本、点击内嵌复制 icon 写剪贴板并弹 toast', (tester) async {
    // Mock 剪贴板 platform channel（无引擎时默认通道永不响应）。
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            final args = call.arguments as Map<Object?, Object?>;
            mockClipboard['text'] = args['text'] as String;
            return null;
          case 'Clipboard.getData':
            return <String, Object?>{'text': mockClipboard['text']};
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: UserMessageBubble(content: '你好，帮我介绍一下你自己'),
        ),
      ),
    );

    expect(find.text('你好，帮我介绍一下你自己'), findsOneWidget);
    // 低调复制入口：仅 icon，无标签按钮组（区别于 AI 气泡的「复制」文字按钮）。
    expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
    expect(find.text('复制'), findsNothing);

    await tester.tap(find.byIcon(Icons.copy_rounded));
    await tester.pump();

    final data = await Clipboard.getData(Clipboard.kTextPlain);
    expect(data?.text, '你好，帮我介绍一下你自己');
    // 复制后弹 toast 提示。
    expect(find.text('已复制'), findsOneWidget);
  });
}
