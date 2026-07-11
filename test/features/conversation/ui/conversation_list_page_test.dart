import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/features/conversation/providers/swipe_dragging_provider.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';

ConversationModel _conv() => const ConversationModel(
      conversationId: 'c1',
      userId: 1,
      name: '测试会话',
    );

class _FakeListNotifier extends ConversationListNotifier {
  @override
  ConversationListState build() =>
      ConvListLoaded(conversations: [_conv()]);
}

void main() {
  test('ConversationListPage 应可导入', () {
    expect(const ConversationListPage(), isA<ConversationListPage>());
  });

  testWidgets('swipeDragging 切换 应 联动列表滚动禁用/恢复（NeverScrollable）',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _FakeListNotifier()),
        ],
        child: const MaterialApp(home: ConversationListPage()),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConversationListPage)),
    );

    // 拖拽中：列表应禁用滚动（至少一个 Scrollable 的 physics 为 NeverScrollable）。
    container.read(swipeDraggingProvider.notifier).setDragging(true);
    await tester.pumpAndSettle();
    final scrollables = tester.widgetList<Scrollable>(find.byType(Scrollable));
    // ignore: avoid_print
    print('DRAG_TRUE physics: ${scrollables.map((s) => s.physics.runtimeType).toList()}');
    expect(
      scrollables.any((s) => s.physics is NeverScrollableScrollPhysics),
      isTrue,
    );

    // 拖拽结束：恢复可滚（无 NeverScrollable）。
    container.read(swipeDraggingProvider.notifier).setDragging(false);
    await tester.pumpAndSettle();
    final restored = tester.widgetList<Scrollable>(find.byType(Scrollable));
    // ignore: avoid_print
    print('DRAG_FALSE physics: ${restored.map((s) => s.physics.runtimeType).toList()}');
    expect(
      restored.any((s) => s.physics is NeverScrollableScrollPhysics),
      isFalse,
    );
  });
}
