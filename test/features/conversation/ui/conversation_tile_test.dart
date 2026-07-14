import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/swipe_dragging_provider.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_tile.dart';

ConversationModel _conv() => const ConversationModel(
      conversationId: 'c1',
      userId: 1,
      name: '测试会话',
    );

void main() {
  testWidgets('侧滑拖拽开始 应 置 swipeDragging=true，结束 应 复位 false',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                ConversationTile(
                  conversation: _conv(),
                  onTap: () {},
                  onDelete: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConversationTile)),
    );
    expect(container.read(swipeDraggingProvider), isFalse);

    // 水平拖拽：onDragStart 触发，应锁定父列表滚动。
    final g = await tester.startGesture(
      tester.getCenter(find.byType(ConversationTile)),
    );
    await g.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(container.read(swipeDraggingProvider), isTrue);

    // 松手：onDragEnd 触发，应恢复父列表滚动。
    await g.up();
    await tester.pump();
    expect(container.read(swipeDraggingProvider), isFalse);
  });
}
