import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_divider.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_list_page.dart';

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

/// 零会话（新账号注册进入）——AI 助手已迁至底部导航 tab，本页应显示空态。
class _EmptyListNotifier extends ConversationListNotifier {
  @override
  ConversationListState build() => const ConvListLoaded(conversations: []);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ConversationListPage 应可导入', () {
    expect(const ConversationListPage(), isA<ConversationListPage>());
  });

  testWidgets('flutter_slidable 嵌入：列表项应被 Slidable 包裹', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _FakeListNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const SizedBox(
            height: 600,
            child: ConversationListPage(),
          ),
        ),
      ),
    );
    // 用 pump(700ms) + extra pump 替代 pumpAndSettle：
    // 1. NebulaRefreshable(EasyRefresh) 有无限 loading 动画
    // 2. AnimatedSwitcher 200ms 过渡期内给 sub-tree 0 高度约束
    //    → 先 pumpWidget 构建 → pump(过渡完成) → pump(布局 re-resolve)
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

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
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const SizedBox(
            height: 600,
            child: ConversationListPage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.byType(SlidableAutoCloseBehavior), findsOneWidget);
  });

  testWidgets('plan 极光主题 C 软分组：tile 之间不再用 NebulaDivider 硬分割线', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _FakeListNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const SizedBox(
            height: 600,
            child: ConversationListPage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    // 软分组：不应再出现任何 [NebulaDivider]。
    expect(
      find.byType(NebulaDivider),
      findsNothing,
      reason: 'plan 极光主题 C：列表 tile 之间用 groupColor 软分组替代 NebulaDivider',
    );
  });

  // ── 零会话（AI 助手已迁至底部导航 tab，本页只渲染真实会话）──
  testWidgets('零会话应显示「暂无会话」空态，且不再有 AI 助手虚拟条目', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationListProvider.overrideWith(() => _EmptyListNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const SizedBox(
            height: 600,
            child: ConversationListPage(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('暂无会话'), findsOneWidget,
        reason: '零会话应呈现空态（AI 入口在导航栏，不占列表）');
    expect(find.byType(Slidable), findsNothing,
        reason: '空态无会话 tile,不应出现左滑删除');
  });
}
