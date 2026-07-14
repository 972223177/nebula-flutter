import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/entrance.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_provider.dart';
import '../providers/swipe_dragging_provider.dart';
import '../../../core/widgets/swipe_action_registry.dart';
import '../../ai_assistant/ui/widgets/ai_assistant_entry_item.dart';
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
              itemCount: conversations.length + 1, // +1: AI 助手虚拟条目
              itemBuilder: (context, index) {
                // plan 微交互：列表项 stagger fadeIn + slideY（30ms 间隔，
                // 上限 15 项 → 总入场 ≤ 450ms）。基于 Entrance 的 Ticker，
                // 配合稳定 key 避免滚动/重建时重放。
                final delay = AppMotion.staggerDelay(index.clamp(0, 15));
                // AI 助手虚拟条目（永远第 1 条），可用性由 AiAssistantEntryItem 内部 watch
                if (index == 0) {
                  return Entrance(
                    key: const ValueKey('ai_assistant_entry'),
                    delay: delay,
                    slideBegin: const Offset(0, 0.25),
                    child: const AiAssistantEntryItem(),
                  );
                }
                final conv = conversations[index - 1];
                return Entrance(
                  key: ValueKey(conv.conversationId),
                  delay: delay,
                  slideBegin: const Offset(0, 0.25),
                  child: ConversationTile(
                    key: ValueKey(conv.conversationId),
                    conversation: conv,
                    onTap: () => context.push(
                      '${RoutePaths.conversations}/${conv.conversationId}',
                    ),
                    onDelete: () => vm.deleteConversation(conv.conversationId),
                  ),
                );
              },
            ),
          ),
        ),
      },
    );
  }
}
