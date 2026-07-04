import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_view_model.dart';
import '../../../core/widgets/swipe_action_registry.dart';
import 'conversation_tile.dart';

/// 会话列表页（纯 UI）。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationListPageViewModelProvider);
    final vm = ref.read(conversationListPageViewModelProvider.notifier);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: switch (state) {
        ConversationListPageLoading() => ShimmerList(
            key: const ValueKey('loading'),
            itemCount: 8,
            builder: (_) => const ShimmerConversationTile(),
          ),
        ConversationListPageError(:final message) => EmptyState(
            key: const ValueKey('error'),
            icon: Icons.error_outline,
            message: '加载失败: $message',
            onRetry: vm.refresh,
          ),
        ConversationListPageReady(:final conversations) =>
          RefreshableListView(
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
                itemCount: conversations.length,
                itemBuilder: (context, index) {
                  final conv = conversations[index];
                  return ConversationTile(
                    conversation: conv,
                    onTap: () => context.push(
                      '${RoutePaths.conversations}/${conv.conversationId}',
                      extra: conv.displayName,
                    ),
                    onDelete: () =>
                        vm.deleteConversation(conv.conversationId),
                  );
                },
              ),
            ),
          ),
      },
    );
  }
}
