import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/chat/ui/message_bubble.dart';

/// MessageBubble 宽度约束测试。
///
/// 验证性能审查 U3 修复：气泡最大宽度改由 [LayoutBuilder] 从父约束取
/// （容器相对值），不再依赖 [MediaQuery]。
void main() {
  // 足够长的内容，确保气泡撑到 maxWidth 上限。
  final longText = 'A' * 200;

  MessageModel makeMessage() => MessageModel(
        localId: 'local-1',
        conversationId: 'conv-1',
        senderUid: 1,
        content: longText,
        clientTs: 1000,
      );

  /// 把气泡放进固定宽度容器中渲染。
  /// [mqWidth] 可选：强制一个与容器不同的 MediaQuery 宽度，用于验证解耦。
  Widget harness({required double containerWidth, double? mqWidth}) {
    // SingleChildScrollView 提供无界高度，避免长文本换行后竖向溢出；
    // 横向约束仍由 SizedBox(width) 决定，不影响 maxWidth 逻辑。
    Widget bubble = SingleChildScrollView(
      child: SizedBox(
        width: containerWidth,
        // isMine:false → 不渲染 MessageStatusIcon，聚焦宽度约束逻辑
        child: MessageBubble(message: makeMessage(), isMine: false),
      ),
    );
    if (mqWidth != null) {
      bubble = MediaQuery(
        data: MediaQueryData(size: Size(mqWidth, 2000)),
        child: bubble,
      );
    }
    return MaterialApp(theme: AppTheme.dark, home: Scaffold(body: bubble));
  }

  /// 取气泡内容 [Container] 的渲染宽度。
  double bubbleWidth(WidgetTester tester) {
    final finder = find
        .ancestor(of: find.text(longText), matching: find.byType(Container))
        .first;
    return tester.getSize(finder).width;
  }

  testWidgets('气泡最大宽度 应为父约束宽度的 75%', (tester) async {
    await tester.pumpWidget(harness(containerWidth: 400));
    expect(bubbleWidth(tester), closeTo(400 * 0.75, 0.5));
  });

  testWidgets('父约束变窄时 气泡宽度应随之自适应', (tester) async {
    await tester.pumpWidget(harness(containerWidth: 240));
    expect(bubbleWidth(tester), closeTo(240 * 0.75, 0.5));
  });

  testWidgets('气泡宽度应由容器约束决定 与 MediaQuery.size 解耦', (tester) async {
    // MediaQuery 宽度设成 2000，但容器仅 400；
    // 旧实现会取 MediaQuery.size.width*0.75(=1500)，新实现取容器*0.75(=300)。
    await tester.pumpWidget(harness(containerWidth: 400, mqWidth: 2000));
    expect(bubbleWidth(tester), closeTo(400 * 0.75, 0.5));
  });
}
