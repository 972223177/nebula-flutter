import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_dialog.dart';
import '../../../core/widgets/swipe_action_registry.dart';
import '../../../core/widgets/swipe_layer.dart';
import '../providers/swipe_dragging_provider.dart';
import '../../conversation/data/models/conversation_model.dart';

/// 会话条目组件。
///
/// 交互规范（Material 3）：
/// - **左滑**：露出右侧"删除"操作按钮（不下发动作），用户主动点按钮才二次弹窗确认。
/// - **长按**：直接展开同一组侧滑操作（与左滑效果一致），便于发现功能。
/// - **单击**：进入会话（已展开时再次点击会先收起）。
/// - 列表滚动会自动收起已展开的侧滑菜单（全局 [SwipeActionController] 控制）。
class ConversationTile extends ConsumerStatefulWidget {
  final ConversationModel conversation;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const ConversationTile({
    super.key,
    required this.conversation,
    required this.onTap,
    this.onDelete,
  });

  @override
  ConsumerState<ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends ConsumerState<ConversationTile>
    with SingleTickerProviderStateMixin {
  static const double _actionWidth = 88;

  AnimationController? _ctrl;
  SwipeActionController? _controller;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    final ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      lowerBound: 0,
      upperBound: 1,
    );
    _ctrl = ctrl;
    _controller = SwipeActionController(
      owner: this,
      open: _open,
      close: _close,
    );
    // 监听 progress，驱动 UI 重建
    ctrl.addListener(_onCtrlChanged);
  }

  void _onCtrlChanged() {
    if (_disposed) return;
    // 进度同步给 SwipeActionController（用于滚动收起检测）；
    // 不再 setState，逐帧重建收敛到 build 内的 AnimatedBuilder。
    _controller?.progress = _ctrl?.value ?? 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _controller?.dispose();
    _ctrl?.dispose();
    super.dispose();
  }

  void _open() {
    final ctrl = _ctrl;
    final ctl = _controller;
    if (ctrl == null || ctl == null) return;
    if (ctrl.value >= 1) return;
    SwipeActionRegistry.setCurrent(ctl);
    ctrl.animateTo(1, curve: Curves.easeOutCubic);
  }

  void _close() {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    if (ctrl.value == 0) return;
    ctrl.animateTo(0, curve: Curves.easeOutCubic);
  }

  void _setFromDrag(double value) {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    // 拖拽期间不走动画，直接 setValue
    ctrl.value = value.clamp(0.0, 1.0);
  }

  void _endDrag() {
    final ctrl = _ctrl;
    final ctl = _controller;
    if (ctrl == null || ctl == null) return;
    final shouldOpen = ctrl.value > 0.5;
    if (shouldOpen) {
      SwipeActionRegistry.setCurrent(ctl);
      ctrl.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      ctrl.animateTo(0, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final conversation = widget.conversation;
    final hasUnread = conversation.unreadCount > 0;
    final canDelete = widget.onDelete != null;

    final tile = Card(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: ListTile(
        leading: Container(
          // 暗色极光：头像外裹品牌主色光晕，强化列表中"焦点头像"的视觉权重。
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: AppElevation.glow(
              theme.colorScheme.primary,
              opacity: 0.28,
              blur: 16,
            ),
          ),
          child: CircleAvatar(
            radius: 26,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              (conversation.displayName.isNotEmpty
                      ? conversation.displayName[0]
                      : '?')
                  .toUpperCase(),
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        title: Text(
          conversation.displayName,
          style: TextStyle(
            fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          conversation.lastMessagePreview ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _formatTime(conversation.lastMessageTs),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (hasUnread) ...[
              AppSpacing.gapXs,
              Container(
                // M3: 未读数胶囊 8dp 水平 / 2dp 垂直,圆角 12dp
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(AppSpacing.md),
                  // 未读胶囊：品牌主色 + 同色光晕，暗色下突出"待读"焦点。
                  boxShadow: AppElevation.glow(
                    theme.colorScheme.primary,
                    opacity: 0.45,
                    blur: 14,
                  ),
                ),
                child: Text(
                  conversation.unreadCount >= 99
                      ? '99+'
                      : '${conversation.unreadCount}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        // 长按 → 触觉反馈 + 展开同一组侧滑操作
        onLongPress: canDelete
            ? () {
                HapticFeedback.mediumImpact();
                _open();
              }
            : null,
        onTap: () {
          if ((_ctrl?.value ?? 0) > 0) {
            _close();
          } else {
            widget.onTap();
          }
        },
      ),
    );

    if (!canDelete) return tile;

    final action = SwipeActionSpec(
      background: theme.colorScheme.errorContainer,
      foreground: theme.colorScheme.onErrorContainer,
      icon: Icons.delete_outline,
      label: '删除',
      onTap: () {
        _close();
        _confirmAndDelete(context);
      },
    );

    // 动画每帧仅重建 SwipeLayer 叶子（progress 驱动），
    // 静态 tile（头像/文字/未读胶囊）作为 child 在帧间引用稳定、不重建。
    return AnimatedBuilder(
      animation: _ctrl!,
      builder: (_, child) => SwipeLayer(
        // 受控组件：父级传入 progress 与手势回调，不再持有 State
        progress: _ctrl!.value,
        onDragUpdate: _setFromDrag,
        onDragStart: () {
          // 拖拽开始：禁用父列表滚动，避免与纵向滚动在手势竞技场争抢（1.10）。
          ref.read(swipeDraggingProvider.notifier).setDragging(true);
          final ctl = _controller;
          if (ctl != null) SwipeActionRegistry.setCurrent(ctl);
        },
        onDragEnd: () {
          ref.read(swipeDraggingProvider.notifier).setDragging(false);
          _endDrag();
        },
        action: action,
        actionWidth: _actionWidth,
        child: child!,
      ),
      child: tile,
    );
  }

  /// 二次确认 → 删除会话（异步模式，dialog 内 spinner）
  Future<void> _confirmAndDelete(BuildContext context) async {
    await NebulaDialog.confirmAsync(
      context,
      title: '删除会话',
      message: '确定删除与「${widget.conversation.displayName}」的会话吗？',
      confirmStyle: NebulaDialogStyle.destructive,
      confirmText: '删除',
      loadingMessage: '正在删除...',
      onConfirm: () async {
        widget.onDelete?.call();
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


