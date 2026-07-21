import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/theme/aurora_colors.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/nebula_avatar.dart';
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
  final bool isFirstInGroup;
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
  ///
  /// 源码根因（flutter_slidable 4.0.3 gesture_detector.dart:77）：
  /// `handleDragStart` 初始 `dragExtent = 0.sign * ... = 0`。展开后
  /// `ratio = -0.20` 时用户右滑，偏移从 0 算起而非 `-0.20 * width`，
  /// 第一帧 `ratio = +0.05` → `_acceptRatio(+0.05)` 不通过（正方向无
  /// startActionPane）→ Slidable 不响应。先 `close(duration: 0)`
  /// 将 ratio 归零重置手势状态缓冲，再 `openEndActionPane()` 正常展开。
  /// close 零时长避免可见「闭→开」闪烁。
  Future<void> _onLongPress() async {
    HapticFeedback.mediumImpact();
    await _slidableController.close(duration: Duration.zero);
    _slidableController.openEndActionPane();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasUnread = widget.conversation.unreadCount > 0;
    final canDelete = widget.onDelete != null;

    // 软分组（plan 极光主题 C）：分组底色与圆角归属现已上移到调用方
    // [NebulaGroup] 容器，本 tile 不再持有 groupColor / 圆角归属参数。
    // 暗色下用 auroraColors.onDeep@0.06 派生（与极光场 seedDeep 协调）。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.06)
        : scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);
    final tile = NebulaListTile(
      backgroundColor: bg,
      isFirstInGroup: widget.isFirstInGroup,
      isLastInGroup: widget.isLastInGroup,
      leading: NebulaAvatar(
        radius: 26,
        glowOpacity: 0.28,
        glowBlur: 16,
        initials: (widget.conversation.displayName.isNotEmpty
                ? widget.conversation.displayName[0]
                : '?')
            .toUpperCase(),
      ),
      title: Text(
        widget.conversation.displayName,
        style: TextStyle(
          fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w500,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      titleTooltip: widget.conversation.displayName,
      subtitle: Text(
        widget.conversation.lastMessagePreview ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.muted(scheme),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatConversationTime(widget.conversation.lastMessageTs),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (hasUnread) ...[
            AppSpacing.gapXs,
            // plan PR2 ①：未读胶囊抽到 [AppBadge.count] 组件统一视觉，
            // 与 home_page 菜单红点共构「主品牌色贯穿」未读语汇。
            AppBadge.count(widget.conversation.unreadCount),
          ],
        ],
      ),
      // 单击：进入会话（flutter_slidable 内置：已展开时再次点击先收起）
      onTap: widget.onTap,
      // 长按：触发触觉反馈 + 程序化展开 Slidable。
      // 注意：Slidable 拦截水平拖拽，NebulaListTile InkWell 不与 Slidable
      // 冲突（flutter_slidable 用 GestureDetector 拦截后不向下传递）。
      onLongPress: canDelete ? _onLongPress : null,
    );

    if (!canDelete) return tile;

    // 用 flutter_slidable 替换自实现 SwipeLayer：
    // - 内置 SlidableBehindMotion 露出动作面板（iOS Mail 风格）；
    // - 内置 SlidableAutoCloseBehavior 列表滚动自动收起；
    // - 每个 tile 持 SlidableController，长按展开 + groupTag 隔离自动收起。
    return Slidable(
    // 左滑露出删除按钮的 extentRatio：20% — 桌面端 540dp 宽下约 108dp，
    // 原 0.25 在桌面端 135dp 浪费大量空白；移动端 72-80dp 仍可接受。
    // 右侧 actionPane 关闭（只支持左滑露出删除）。
    key: ValueKey(
      'conversation_slidable_${widget.conversation.conversationId}',
    ),
    groupTag: 'conversation_list',
    controller: _slidableController,
    endActionPane: ActionPane(
      motion: const BehindMotion(),
      extentRatio: 0.20,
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
}

/// 会话时间格式化（边界逻辑，纯函数便于单测）。
///
/// 规则（与本地化约定一致）：
/// - [ts] 为空/非法 → 空串；
/// - 今天 → `HH:mm`；
/// - 昨天 → "昨天"；
/// - 7 天内（不含今/昨）→ 星期几（`EEEE`）；
/// - 更早 → `MM/dd`。
///
/// [now] 可注入固定时钟以便测试；默认取 [DateTime.now]。
String formatConversationTime(int? ts, [DateTime? now]) {
  if (ts == null || ts <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(ts);
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final msgDate = DateTime(dt.year, dt.month, dt.day);

  if (msgDate == today) return DateFormat('HH:mm').format(dt);
  if (today.difference(msgDate).inDays == 1) return '昨天';
  if (msgDate.isAfter(n.subtract(const Duration(days: 7)))) {
    return DateFormat('EEEE').format(dt);
  }
  return DateFormat('MM/dd').format(dt);
}
