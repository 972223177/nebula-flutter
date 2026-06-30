import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_view_model.dart';
import 'conversation_tile.dart';

/// 会话列表页（纯 UI）。
///
/// 数据全部走 conversationListPageViewModelProvider，
/// 不直接 watch conversationListProvider。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationListPageViewModelProvider);
    final vm = ref.read(conversationListPageViewModelProvider.notifier);

    return switch (state) {
      ConversationListPageLoading() =>
        ShimmerList(
          itemCount: 8,
          builder: (_) => const ShimmerConversationTile(),
        ),
      ConversationListPageError(:final message) =>
        Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('加载失败: $message'),
              const SizedBox(height: 16),
              FilledButton(onPressed: vm.refresh, child: const Text('重试')),
            ],
          ),
        ),
      ConversationListPageReady(:final conversations) =>
        conversations.isEmpty
            ? const Center(child: Text('暂无会话'))
            : RefreshIndicator(
                onRefresh: vm.refresh,
                child: ListView.builder(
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
