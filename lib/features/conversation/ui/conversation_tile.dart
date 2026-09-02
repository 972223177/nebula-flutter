import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_text.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/widgets/app_badge.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';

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
/// - 长按展开由 `Slidable.of` 操作 `Slidable` 内部自管 controller，无需全局注册表。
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

class _ConversationTileState extends ConsumerState<ConversationTile> {
  /// 长按展开：触觉反馈 + 程序化打开 / 收起 Slidable。
  ///
  /// **不持持久 [SlidableController]**：通过 [Slidable.of] 拿到 [Slidable]
  /// 内部自管的 controller 操作。[context] 必须是 [Slidable] 子树内部的
  /// context（由 [Builder] 提供），否则 [Slidable.of] 向上找不到自身返回
  /// null。这样 tile 随 widget 树重建（启动 loading→loaded 的
  /// [AnimatedSwitcher] 切换、后台回前台整树重建）时，[Slidable] 子 State
  /// 一并重建、controller 复位 closed，从根上消除「孤儿展开态」——旧实现
  /// 手动持有 controller 跨重建存活，与 [SlidableAutoCloseBehavior] 收起
  /// 协调脱节，致某 tile 残留展开且无法收起。
  ///
  /// 通过 [SlidableController.ratio] 判断当前是否已展开，实现 toggle：
  /// 已展开则收起，否则展开（groupTag='conversation_list' 保证同组只一个）。
  Future<void> _onLongPress(BuildContext slidableContext) async {
    final controller = Slidable.of(slidableContext);
    if (controller == null) return;
    HapticFeedback.mediumImpact();
    if (controller.ratio > 0) {
      await controller.close();
    } else {
      await controller.openEndActionPane();
    }
  }

  @override
  Widget build(BuildContext context) {
    final canDelete = widget.onDelete != null;

    if (!canDelete) return _buildTile(slidableCtx: null);

    // 用 flutter_slidable 替换自实现 SwipeLayer：
    // - 内置 SlidableBehindMotion 露出动作面板（iOS Mail 风格）；
    // - 内置 SlidableAutoCloseBehavior 列表滚动自动收起；
    // - controller 由 Slidable 内部自管，长按经 Slidable.of 操作，重建即复位。
    //
    // Builder 提供 Slidable 子树内部的 context 给 _onLongPress——Slidable.of
    // 需从 descendant 向上查找自身，否则返回 null（见 [Slidable.of] 语义）。
    return Slidable(
      // 左滑露出删除按钮的 extentRatio：20% — 桌面端 540dp 宽下约 108dp，
      // 原 0.25 在桌面端 135dp 浪费大量空白；移动端 72-80dp 仍可接受。
      // 右侧 actionPane 关闭（只支持左滑露出删除）。
      key: ValueKey(
        'conversation_slidable_${widget.conversation.conversationId}',
      ),
      groupTag: 'conversation_list',
      endActionPane: ActionPane(
        motion: const BehindMotion(),
        extentRatio: 0.20,
        children: [
          SlidableAction(
            onPressed: (_) => _confirmAndDelete(context, ref),
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
            foregroundColor:
                Theme.of(context).colorScheme.onErrorContainer,
            icon: Icons.delete_outline,
            label: '删除',
          ),
        ],
      ),
      // 列表滚动自动收起已展开的 Slidable
      child: Builder(
        builder: (ctx) => _buildTile(slidableCtx: ctx),
      ),
    );
  }

  /// 构建 tile 内容（[NebulaListTile]）。
  ///
  /// [slidableCtx] 为 [Slidable] 子树内部的 context（由 [Builder] 提供）；
  /// 为 null 表示本 tile 无侧滑（[onDelete] 为 null），此时不挂长按。
  Widget _buildTile({required BuildContext? slidableCtx}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasUnread = widget.conversation.unreadCount > 0;
    final canDelete = widget.onDelete != null;

    // 软分组（plan 极光主题 C）：分组底色与圆角归属现已上移到调用方
    // [NebulaGroup] 容器，本 tile 不再持有 groupColor / 圆角归属参数。
    final bg = sectionBg(context);
    return NebulaListTile(
      backgroundColor: bg,
      isFirstInGroup: widget.isFirstInGroup,
      isLastInGroup: widget.isLastInGroup,
      leading: NebulaAvatar(
        radius: 26,
        glowOpacity: 0.28,
        glowBlur: 16,
        initials: widget.conversation.displayName.isNotEmpty
            ? widget.conversation.displayName[0].toUpperCase()
            : null,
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
      // 长按：触发触觉反馈 + 程序化展开 Slidable。需 Slidable 子树内 context。
      onLongPress: canDelete && slidableCtx != null
          ? () => _onLongPress(slidableCtx)
          : null,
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
///
/// **性能（2026-09-02）**：`DateFormat` 构造需解析 pattern + ICU 数据，
/// 属昂贵操作；会话列表每行每次 build 都会调用本函数，故将 3 种 pattern
/// 缓存为顶层常量复用（`DateFormat.format` 只读，可安全复用）。
final DateFormat _kTimeFmt = DateFormat('HH:mm');
final DateFormat _kWeekdayFmt = DateFormat('EEEE');
final DateFormat _kDateFmt = DateFormat('MM/dd');

String formatConversationTime(int? ts, [DateTime? now]) {
  if (ts == null || ts <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(ts);
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final msgDate = DateTime(dt.year, dt.month, dt.day);

  if (msgDate == today) return _kTimeFmt.format(dt);
  if (today.difference(msgDate).inDays == 1) return '昨天';
  if (msgDate.isAfter(n.subtract(const Duration(days: 7)))) {
    return _kWeekdayFmt.format(dt);
  }
  return _kDateFmt.format(dt);
}
