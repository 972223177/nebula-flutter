import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_dialog.dart';
import '../../../core/widgets/nebula_list_tile.dart';
import '../providers/conversation_list_provider.dart';
import '../../conversation/data/models/conversation_model.dart';

/// 会话条目组件。
///
/// 交互规范：
/// - **单击**：进入会话（已展开时再次点击先收起——Slidable 内置行为）。
/// - **长按**：触发触觉反馈 + 程序化展开 Slidable（展示删除按钮）。
/// - **左滑**：露出右侧"删除"操作按钮（flutter_slidable 内置 `BehindMotion`）。
/// - **列表滚动 / 新长按其他 tile**：自动收起已展开的 Slidable
///   （`SlidableAutoCloseBehavior` + `groupTag` 隔离）。
///
/// 视觉规范（plan PR1B + plan 后续长按展开）：
/// - 暗色极光下用 [NebulaListTile] 取代原 `Card(child: ListTile)`，避免
///   M3 stock 卡片化与极光语言冲突；
/// - 长按展开由每个 tile 内部持 `SlidableController`，无需全局注册表。
class ConversationTile extends ConsumerStatefulWidget {
  final ConversationModel conversation;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  /// 分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 分组末项（底部带圆角）。
  final bool isLastInGroup;

  const ConversationTile({
    super.key,
    required this.conversation,
    required this.onTap,
    this.onDelete,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
  });

  @override
  ConsumerState<ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends ConsumerState<ConversationTile>
    with SingleTickerProviderStateMixin {
  // 每个 tile 持自己的 SlidableController，flutter_slidable 内部用 groupTag
  // 协调"同时只有一个展开 + 新展开自动收起其他已展开项"。
  late final SlidableController _slidableController;

  @override
  void initState() {
    super.initState();
    _slidableController = SlidableController(this);
  }

  @override
  void dispose() {
    _slidableController.dispose();
    super.dispose();
  }

  /// 长按展开：触觉反馈 + 程序化打开 Slidable（plan 后续修复）。
  ///
  /// flutter_slidable v4 API：SlidableController.openEndActionPane() 触发
  /// BehindMotion 展开右端动作面板；groupTag='conversation_list' 保证同组
  /// 内只有一个 tile 处于展开态（新展开自动收起其他）。
  void _onLongPress() {
    HapticFeedback.mediumImpact();
    _slidableController.openEndActionPane();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasUnread = widget.conversation.unreadCount > 0;
    final canDelete = widget.onDelete != null;

    final tile = Padding(
      // 保留原 Card 的 horizontal/vertical 间距（与列表其他元素一致），
      // 内层用 NebulaListTile 替代 Card 容器，避免极光主场下 M3 stock
      // 卡片化的视觉割裂。
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: NebulaListTile(
        isFirstInGroup: widget.isFirstInGroup,
        isLastInGroup: widget.isLastInGroup,
        leading: Container(
          // 暗色极光：头像外裹品牌主色光晕，强化列表中"焦点头像"的视觉权重。
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: AppElevation.glow(
              scheme.primary,
              opacity: 0.28,
              blur: 16,
            ),
          ),
          child: CircleAvatar(
            radius: 26,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              (widget.conversation.displayName.isNotEmpty
                      ? widget.conversation.displayName[0]
                      : '?')
                  .toUpperCase(),
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        title: Text(
          widget.conversation.displayName,
          style: TextStyle(
            fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          widget.conversation.lastMessagePreview ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _formatTime(widget.conversation.lastMessageTs),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (hasUnread) ...[
              AppSpacing.gapXs,
              Container(
                // 未读数胶囊：8dp 水平 / 2dp 垂直，圆角 12dp
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(AppSpacing.md),
                  // 未读胶囊：品牌主色 + 同色光晕，暗色下突出"待读"焦点。
                  boxShadow: AppElevation.glow(
                    scheme.primary,
                    opacity: 0.45,
                    blur: 14,
                  ),
                ),
                child: Text(
                  widget.conversation.unreadCount >= 99
                      ? '99+'
                      : '${widget.conversation.unreadCount}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        // 单击：进入会话（flutter_slidable 内置：已展开时再次点击先收起）
        onTap: widget.onTap,
        // 长按：触发触觉反馈 + 程序化展开 Slidable。
        // 注意：Slidable 拦截水平拖拽，NebulaListTile InkWell 不与 Slidable
        // 冲突（flutter_slidable 用 GestureDetector 拦截后不向下传递）。
        onLongPress: canDelete ? _onLongPress : null,
      ),
    );

    if (!canDelete) return tile;

    // 用 flutter_slidable 替换自实现 SwipeLayer：
    // - 内置 SlidableBehindMotion 露出动作面板（iOS Mail 风格）；
    // - 内置 SlidableAutoCloseBehavior 列表滚动自动收起；
    // - 每个 tile 持 SlidableController，长按展开 + groupTag 隔离自动收起。
    return Slidable(
      // 左滑露出删除按钮的 extentRatio：25% = 88dp（与原 _actionWidth 相当）。
      // 右侧 actionPane 关闭（只支持左滑露出删除）。
      key: ValueKey(
        'conversation_slidable_${widget.conversation.conversationId}',
      ),
      groupTag: 'conversation_list',
      controller: _slidableController,
      endActionPane: ActionPane(
        motion: const BehindMotion(),
        extentRatio: 0.25,
        children: [
          SlidableAction(
            onPressed: (_) => _confirmAndDelete(context, ref),
            backgroundColor: scheme.errorContainer,
            foregroundColor: scheme.onErrorContainer,
            icon: Icons.delete_outline,
            label: '删除',
          ),
        ],
      ),
      // 列表滚动自动收起已展开的 Slidable
      child: tile,
    );
  }

  /// 二次确认 → 删除会话（异步模式，dialog 内 spinner）
  Future<void> _confirmAndDelete(BuildContext context, WidgetRef ref) async {
    await NebulaDialog.confirmAsync(
      context,
      title: '删除会话',
      message: '确定删除与「${widget.conversation.displayName}」的会话吗？',
      confirmStyle: NebulaDialogStyle.destructive,
      confirmText: '删除',
      loadingMessage: '正在删除...',
      onConfirm: () async {
        ref
            .read(conversationListProvider.notifier)
            .deleteConversation(widget.conversation.conversationId);
        return true;
      },
    );
  }

  String _formatTime(int? ts) {
    if (ts == null || ts <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDate = DateTime(dt.year, dt.month, dt.day);

    if (msgDate == today) return DateFormat('HH:mm').format(dt);
    if (today.difference(msgDate).inDays == 1) return '昨天';
    if (now.weekday - dt.weekday < 7 &&
        msgDate.isAfter(now.subtract(const Duration(days: 7)))) {
      return DateFormat('EEEE').format(dt);
    }
    return DateFormat('MM/dd').format(dt);
  }
}
