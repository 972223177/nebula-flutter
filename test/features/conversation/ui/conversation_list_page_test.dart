import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/nebula_divider.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

ConversationModel _conv({String id = 'c1', String name = '测试会话'}) =>
    ConversationModel(conversationId: id, userId: 1, name: name);

class _FakeListNotifier extends ConversationListNotifier {
  @override
  ConversationListState build() => ConvListLoaded(
    conversations: [
      _conv(id: 'c1', name: '会话 1'),
      _conv(id: 'c2', name: '会话 2'),
      _conv(id: 'c3', name: '会话 3'),
    ],
  );
}

void main() {
  test('ConversationListPage 应可导入', () {
    expect(const ConversationListPage(), isA<ConversationListPage>());
  });

  testWidgets('flutter_slidable 嵌入：列表项应被 Slidable 包裹', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _FakeListNotifier()),
          // 隔离 AiAssistantEntryItem 对 aiChatAvailableProvider 的 watch
          // 依赖（其底层用 SharedPreferences，需要 AppInit 初始化）。
          aiChatAvailableProvider.overrideWithValue(false),
        ],
        child: const MaterialApp(home: ConversationListPage()),
      ),
    );
    await tester.pumpAndSettle();

    // conversation_tile 因 onDelete 非 null（vm.deleteConversation）应被
    // Slidable 包裹。SlidableAutoCloseBehavior 在外层负责列表滚动收起。
    expect(
      find.byType(Slidable),
      findsWidgets,
      reason: '列表项应被 Slidable 包裹（左滑露出删除按钮）',
    );
  });

  testWidgets('SlidableAutoCloseBehavior 应 包裹 ListView（自动收起）', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _FakeListNotifier()),
          aiChatAvailableProvider.overrideWithValue(false),
        ],
        child: const MaterialApp(home: ConversationListPage()),
      ),
    );
    await tester.pumpAndSettle();

    // SlidableAutoCloseBehavior 嵌入 ListView 外层，确保列表滚动时
    // 已展开的 Slidable 自动收起（替代自实现 SwipeActionRegistry.closeAll）。
    expect(find.byType(SlidableAutoCloseBehavior), findsOneWidget);
  });

  testWidgets('tile 之间应 被 NebulaDivider 视觉分隔（aurora 极光渐变 hairline）', (
    tester,
  ) async {
    // 列表项 4 个（AI 助手虚拟条目 + 3 个会话），相邻项之间应有 3 个
    // NebulaDivider（ListView.separated 的标准行为）。
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _FakeListNotifier()),
          aiChatAvailableProvider.overrideWithValue(false),
        ],
        child: const MaterialApp(home: ConversationListPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byType(NebulaDivider),
      findsNWidgets(3),
      reason: '4 个列表项之间应 渲染 3 个 NebulaDivider 极光渐变 hairline',
    );
  });
}
