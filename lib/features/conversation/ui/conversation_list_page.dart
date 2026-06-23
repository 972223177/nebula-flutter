import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/top_notification.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_provider.dart';
import 'conversation_tile.dart';

/// 会话列表页。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationListProvider);

    ref.listen(conversationListProvider, (prev, next) {
      if (next is ConvListError && prev is! ConvListError) {
        TopNotification.showError(context, next.message);
      }
    });

    if (state is ConvListLoading) {
      return ShimmerList(
        itemCount: 8,
        builder: (_) => const ShimmerConversationTile(),
      );
    }

    if (state is ConvListError) {
      final error = state as ConvListError;
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('加载失败: ${error.message}'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () =>
                  ref.read(conversationListProvider.notifier).refresh(),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (state is ConvListLoaded) {
      final conversations = state.conversations;

      if (conversations.isEmpty) {
        return const Center(child: Text('暂无会话'));
      }

      return ListView.builder(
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
      );
    }

    return const SizedBox.shrink();
  }
}
