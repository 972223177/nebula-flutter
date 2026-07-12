import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../model_management/providers/model_provider.dart';
import '../providers/conversation_list_provider.dart';
import '../providers/swipe_dragging_provider.dart';
import '../../../core/widgets/swipe_action_registry.dart';
import '../../ai_assistant/ui/widgets/ai_assistant_entry_tile.dart';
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
              physics: dragging
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemCount: conversations.length + 1, // +1: AI 助手条目
              itemBuilder: (context, index) {
                // AI 助手虚拟条目（永远第 1 条）
                if (index == 0) {
                  final aiAvailable = ref.watch(aiChatAvailableProvider);
                  if (!aiAvailable) return const SizedBox.shrink();
                  return AiAssistantEntryTile(
                    onTap: () {
                      final modelState = ref.read(modelProviderProvider);
                      final hasModel = modelState is ModelProviderReady
                          && modelState.downloadedIds.any((id) => id != 'minilm_embed');
                      if (!hasModel) {
                        context.push(RoutePaths.modelSetup);
                      } else {
                        context.push(RoutePaths.aiAssistant);
                      }
                    },
                  );
                }
                final conv = conversations[index - 1];
                return ConversationTile(
                  key: ValueKey(conv.conversationId),
                  conversation: conv,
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
