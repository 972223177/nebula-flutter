import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/entrance.dart';
import 'package:nebula_flutter/core/widgets/nebula_refreshable.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_entry_item.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_tile.dart';

/// 会话列表页（纯 UI）。
///
/// 软分组（plan 极光主题 C）：AI 助手虚拟条目 + 所有会话 tile 由
/// [NebulaGroup] 软分组容器包裹（固定底色 + 圆角归属），替代原
/// [ListView.separated] + [NebulaDivider] 硬分割线，消除"满屏极光分割线"
/// 视觉割裂。
class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 缺陷 C-4:页面只订阅 [ConvListProjection](ids 顺序 + 加载/错误态)。
    // 任何单条会话内容变更(未读/预览/时间戳)不再触发整页 rebuild,
    // 变更 tile 由 [_LiveConversationTile] 经 conversationByIdProvider
    // item 级订阅局部刷新。
    final projection = ref.watch(
      conversationListProvider.select(convListProjection),
    );
    final vm = ref.read(conversationListProvider.notifier);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: switch (projection) {
        ConvListProjection(loading: true) => ShimmerList(
          key: const ValueKey('loading'),
          itemCount: 8,
          builder: (_) => const ShimmerConversationTile(),
        ),
        ConvListProjection(error: final message?) => EmptyState(
          key: const ValueKey('error'),
          icon: Icons.error_outline,
          message: '加载失败: $message',
          onRetry: vm.refresh,
        ),
        ConvListProjection(:final ids) => NebulaRefreshable(
          key: const ValueKey('ready'),
          onRefresh: vm.refresh,
          emptyBuilder: ids.isEmpty
              ? (_) => const EmptyState(
                    icon: Icons.chat_bubble_outline,
                    message: '暂无会话',
                  )
              : null,
          // plan PR1B 后续修复：用 flutter_slidable 替换自实现 SwipeLayer。
          // SlidableAutoCloseBehavior 内置：
          // - 列表滚动自动收起已展开 Slidable
          // - 新展开自动收起其他已展开 Slidable（groupTag 隔离）
          //
          // plan 极光主题 C：去掉 [ListView.separated] 的 [NebulaDivider] 硬
          // 分割线，改用 [NebulaGroup] 软分组容器接管底色 + 圆角归属（底色
          // 固定为 surfaceContainerLow @ surfaceScrim，与 Scaffold 区分）。
          // [NebulaGroup.builder] 内部为惰性 ListView.builder，恢复虚拟化；
          // 原 ListView 的整组上下间距（gap）由下方垂直 padding 保留，
          // NebulaGroup 自带水平 margin 让底色横贯到屏幕边缘。
          child: SlidableAutoCloseBehavior(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              itemCount: ids.length + 1, // +1: AI 助手虚拟条目
                itemBuilder: (context, index) {
                  final delay = AppMotion.staggerDelay(index.clamp(0, 15));
                  // 机器人助手永久第 1 条（index=0），与会话 tile 共组软分组：
                  // AI 助手为组首（顶部圆角），最后一个会话为组尾（底部圆角）。
                  final totalItems = ids.length + 1;
                  final isFirst = index == 0;
                  final isLast = index == totalItems - 1;
                  final child = index == 0
                      ? Entrance(
                          key: const ValueKey('ai_assistant_entry'),
                          delay: delay,
                          slideBegin: const Offset(0, 0.25),
                          child: AiAssistantEntryItem(
                            isFirstInGroup: true,
                            isLastInGroup: totalItems == 1,
                          ),
                        ) as Widget
                      : Entrance(
                          key: ValueKey(ids[index - 1]),
                          delay: delay,
                          slideBegin: const Offset(0, 0.25),
                          child: _LiveConversationTile(
                            conversationId: ids[index - 1],
                            isFirstInGroup: isFirst,
                            isLastInGroup: isLast,
                            onTap: () => context.push(
                              '${RoutePaths.conversations}/${ids[index - 1]}',
                            ),
                            onDelete: () =>
                                vm.deleteConversation(ids[index - 1]),
                          ),
                        );
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                    child: child,
                  );
                },
              ),
            ),
          ),
      },
    );
  }
}

/// 单条会话 tile 的 item 级订阅壳(缺陷 C-4)。
///
/// 经 [conversationByIdProvider] 只订阅本会话的模型:列表 state 重发时,
/// 仅当本会话字段值真正变化([ConversationModel] 值相等判等)才重建;
/// 无关会话变更对本 tile 零影响。
///
/// 独立包装而非直接改 [ConversationTile]:后者还被 group_list_page 以
/// 直接传 model 的方式复用(不走 conversationListProvider),保持其 API 不变。
class _LiveConversationTile extends ConsumerWidget {
  const _LiveConversationTile({
    required this.conversationId,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.onTap,
    required this.onDelete,
  });

  final String conversationId;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversation = ref.watch(conversationByIdProvider(conversationId));
    // 会话已删除(列表 ids 尚未同步的一帧内)安全兜底。
    if (conversation == null) return const SizedBox.shrink();
    return ConversationTile(
      key: ValueKey(conversationId),
      conversation: conversation,
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      onTap: onTap,
      onDelete: onDelete,
    );
  }
}
