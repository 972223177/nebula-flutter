import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_dialog.dart';
import '../../conversation/data/models/conversation_model.dart';

/// 会话条目组件。
///
/// 交互规范（Material 3）：
/// - **左滑**：露出右侧"删除"操作按钮（不下发动作），用户主动点按钮才二次弹窗确认。
/// - **长按**：直接展开同一组侧滑操作（与左滑效果一致），便于发现功能。
/// - **单击**：进入会话（已展开时再次点击会先收起）。
/// - 列表滚动会自动收起已展开的侧滑菜单（全局 [SwipeActionController] 控制）。
class ConversationTile extends StatefulWidget {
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
  State<ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends State<ConversationTile>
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
    // 同步给 controller（用于滚动收起时检测）
    _controller?.progress = _ctrl?.value ?? 0;
    // 触发 UI 重建，让 _SwipeLayer 的 progress 参数变化
    if (mounted) setState(() {});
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
        leading: CircleAvatar(
          radius: 26,
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Text(
            (conversation.displayName.isNotEmpty
                    ? conversation.displayName[0]
                    : '?')
                .toUpperCase(),
            style: TextStyle(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
              fontSize: 18,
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
              const SizedBox(height: 4),
              Container(
                // M3: 未读数胶囊 8dp 水平 / 2dp 垂直,圆角 12dp
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(AppSpacing.md),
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

    final action = _SwipeActionSpec(
      background: theme.colorScheme.errorContainer,
      foreground: theme.colorScheme.onErrorContainer,
      icon: Icons.delete_outline,
      label: '删除',
      onTap: () {
        _close();
        _confirmAndDelete(context);
      },
    );

    return _SwipeLayer(
      // 受控组件：父级传入 progress 与手势回调，不再持有 State
      progress: _ctrl?.value ?? 0,
      onDragUpdate: _setFromDrag,
      onDragStart: () {
        final ctl = _controller;
        if (ctl != null) SwipeActionRegistry.setCurrent(ctl);
      },
      onDragEnd: _endDrag,
      action: action,
      actionWidth: _actionWidth,
      child: tile,
    );
  }

  /// 二次确认 → 删除会话
  Future<void> _confirmAndDelete(BuildContext context) async {
    final ok = await NebulaDialog.destructive(
      context,
      title: '删除会话',
      message: '确定删除与「${widget.conversation.displayName}」的会话吗？',
      confirmText: '删除',
    );
    if (ok) widget.onDelete?.call();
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

// ============================================================================
// 侧滑层 — 无状态（受控组件）
// ============================================================================

class _SwipeActionSpec {
  final Color background;
  final Color foreground;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SwipeActionSpec({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.label,
    required this.onTap,
  });
}

/// 受控的左滑操作层。完全无状态，所有动画/进度由父级管理。
class _SwipeLayer extends StatelessWidget {
  final double progress; // 0..1
  final _SwipeActionSpec action;
  final double actionWidth;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragStart;
  final VoidCallback onDragEnd;
  final Widget child;

  const _SwipeLayer({
    required this.progress,
    required this.action,
    required this.actionWidth,
    required this.onDragUpdate,
    required this.onDragStart,
    required this.onDragEnd,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // 关键: 用 IntrinsicHeight 强制 Stack 的高度 = 前景 Card 的实际高度,
    // 背景 Container 通过 Positioned.fill 跟随该高度,不再溢出.
    return IntrinsicHeight(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 背景层：露出删除按钮
          // M3: clipBehavior.antiAlias 防止 Card 投影与红色背景混合形成"伪边框"
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, // 12dp
                vertical: AppSpacing.xs, // 4dp (与 Card margin 一致)
              ),
              child: Container(
                alignment: Alignment.centerRight,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: action.background,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: SizedBox(
                  width: actionWidth,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: action.onTap,
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(AppSpacing.radiusMd),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(action.icon, color: action.foreground),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            action.label,
                            style: TextStyle(
                              color: action.foreground,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 前景：可滑动的 tile（受 progress 控制）
          Transform.translate(
            offset: Offset(-progress * actionWidth, 0),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => onDragStart(),
              onHorizontalDragUpdate: (details) {
                final delta = -details.primaryDelta! / actionWidth;
                onDragUpdate(progress + delta);
              },
              onHorizontalDragEnd: (_) => onDragEnd(),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 全局控制器 — 替代 GlobalKey 跨层访问
// ============================================================================

/// 单 tile 控制器：暴露给全局注册表，避免 GlobalKey。
class SwipeActionController {
  final Object owner; // 持有者（State），用于 identical 比较
  final VoidCallback open;
  VoidCallback? _closeRef; // 可置空的安全引用
  double progress = 0;
  bool _disposed = false;

  SwipeActionController({
    required this.owner,
    required this.open,
    required VoidCallback close,
  }) : _closeRef = close;

  void close() {
    if (_disposed) return;
    _closeRef?.call();
  }

  void dispose() {
    _disposed = true;
    _closeRef = null;
    if (identical(SwipeActionRegistry._current, this)) {
      SwipeActionRegistry._current = null;
    }
  }
}

/// 全局注册表：当前打开的 swipable。
/// 列表滚动 / 外部点击时调用 [closeAll]。
class SwipeActionRegistry {
  static SwipeActionController? _current;

  static SwipeActionController? get current => _current;

  static void setCurrent(SwipeActionController c) {
    if (identical(_current, c)) return;
    _current?.close();
    _current = c;
  }

  static void closeAll() {
    _current?.close();
    _current = null;
  }
}
