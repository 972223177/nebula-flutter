import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_view_model.dart';
import 'conversation_tile.dart';

/// 会话列表页（纯 UI）。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationListPageViewModelProvider);
    final vm = ref.read(conversationListPageViewModelProvider.notifier);

    return switch (state) {
      ConversationListPageLoading() => ShimmerList(
          itemCount: 8,
          builder: (_) => const ShimmerConversationTile(),
        ),
      ConversationListPageError(:final message) => EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: $message',
          onRetry: vm.refresh,
        ),
      ConversationListPageReady(:final conversations) => RefreshIndicator(
          onRefresh: vm.refresh,
          child: conversations.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(
                      height: double.infinity,
                      child: EmptyState(
                        icon: Icons.chat_bubble_outline,
                        message: '暂无会话',
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  itemCount: conversations.length,
                  itemBuilder: (context, index) {
                    final conv = conversations[index];
                    return ConversationTile(
                      conversation: conv,
                      onTap: () => context.go(
                        '${RoutePaths.conversations}/${conv.conversationId}',
                      ),
                    );
                  },
                ),
        ),
    };
  }
}
