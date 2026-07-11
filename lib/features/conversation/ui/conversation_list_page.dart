import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_provider.dart';
import '../providers/swipe_dragging_provider.dart';
import '../../../core/widgets/swipe_action_registry.dart';
import 'conversation_tile.dart';

/// 会话列表页（纯 UI）。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationListProvider);
    final vm = ref.read(conversationListProvider.notifier);
    // 侧滑拖拽中禁用列表滚动，避免与横向拖拽争抢（1.10）。
    final dragging = ref.watch(swipeDraggingProvider);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: switch (state) {
        ConvListLoading() => ShimmerList(
          key: const ValueKey('loading'),
          itemCount: 8,
          builder: (_) => const ShimmerConversationTile(),
        ),
        ConvListError(:final message) => EmptyState(
          key: const ValueKey('error'),
          icon: Icons.error_outline,
          message: '加载失败: $message',
          onRetry: vm.refresh,
        ),
        ConvListLoaded(:final conversations) => RefreshableListView(
          key: const ValueKey('ready'),
          onRefresh: vm.refresh,
          isEmpty: conversations.isEmpty,
          emptyBuilder: (_) => const EmptyState(
            icon: Icons.chat_bubble_outline,
            message: '暂无会话',
          ),
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) {
              SwipeActionRegistry.closeAll();
              return false;
            },
            child: ListView.builder(
              // 拖拽侧滑期间禁用列表纵向滚动，避免与横向拖拽在手势竞技场争抢
              // （斜向滑动展开不稳 / 已展开仍可纵向滚产生抖动，见 1.10）。
              physics: dragging
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemCount: conversations.length,
              itemBuilder: (context, index) {
                final conv = conversations[index];
                return ConversationTile(
                  key: ValueKey(conv.conversationId),
                  conversation: conv,
                  // 标题由 ChatPage 自 SSOT(conversations 表)派生,无需经路由透传
                  onTap: () => context.push(
                    '${RoutePaths.conversations}/${conv.conversationId}',
                  ),
                  onDelete: () => vm.deleteConversation(conv.conversationId),
                );
              },
            ),
          ),
        ),
      },
    );
  }
}
