import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/entrance.dart';
import '../../../core/widgets/refreshable_list_view.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../providers/conversation_list_provider.dart';
import '../../ai_assistant/ui/widgets/ai_assistant_entry_item.dart';
import 'conversation_tile.dart';

/// 会话列表页（纯 UI）。
///
/// 软分组（plan 极光主题 C）：AI 助手虚拟条目 + 所有会话 tile 共享
/// [groupColor] + 圆角归属（[isFirstInGroup] / [isLastInGroup]）形成 M3
/// 软分组容器，替代原 [ListView.separated] + [NebulaDivider] 硬分割线，
/// 消除"满屏极光分割线"视觉割裂。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationListProvider);
    final vm = ref.read(conversationListProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    // 软分组底色：surfaceContainerLow @ 0.5 alpha，与 Scaffold 底色
    // (seedDeep) 区分开但足够低调，避免抢主品牌色风头。
    final groupColor = scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);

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
          // plan PR1B 后续修复：用 flutter_slidable 替换自实现 SwipeLayer。
          // SlidableAutoCloseBehavior 内置：
          // - 列表滚动自动收起已展开 Slidable
          // - 新展开自动收起其他已展开 Slidable（groupTag 隔离）
          //
          // plan 极光主题 C：去掉 [ListView.separated] 的 [NebulaDivider] 硬
          // 分割线，改用 [groupColor] + 圆角归属的 M3 软分组容器。
          // ListView padding 控制整组上下间距（gap），让 groupColor 横贯到
          // 屏幕边缘，避免"组内 tile 两侧有缝"的视觉割裂。
          child: SlidableAutoCloseBehavior(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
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
                    child: AiAssistantEntryItem(
                      isFirstInGroup: true,
                      // 单独一组（AI 助手与 sessions 中间无 divider）时
                      // 自身也作为末项，四周圆角。
                      isLastInGroup: conversations.isEmpty,
                      groupColor: groupColor,
                    ),
                  );
                }
                final conv = conversations[index - 1];
                final isLast = index == conversations.length;
                return Entrance(
                  key: ValueKey(conv.conversationId),
                  delay: delay,
                  slideBegin: const Offset(0, 0.25),
                  child: ConversationTile(
                    key: ValueKey(conv.conversationId),
                    conversation: conv,
                    // 软分组：第一个会话 tile（index == 1）顶部圆角；
                    // 最后一个会话 tile 底部圆角；中间项无圆角。
                    isFirstInGroup: index == 1,
                    isLastInGroup: isLast,
                    groupColor: groupColor,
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
