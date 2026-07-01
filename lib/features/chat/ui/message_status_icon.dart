import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/widgets/refresh_button.dart' show RefreshColors;
import '../../../../core/widgets/stroke_icon.dart';
import '../data/models/message_model.dart';

/// 消息状态图标，带描边动画。
///
/// ```
/// sending(旋转) ──→ sent/delivered/read(勾画 350ms) ──→ 停留 1.2s ──→ 静态图标
///               └──→ failed(叉画 350ms) ──→ 停留 2s ──→ 静态图标
/// ```
///
/// 动画仅在新消息刚完成时触发一次；静态展示时直接渲染最终图标。
class MessageStatusIcon extends StatefulWidget {
  final String localId;
  final MessageStatus status;
  final VoidCallback? onRetry;

  const MessageStatusIcon({
    super.key,
    required this.localId,
    required this.status,
    this.onRetry,
  });

  @override
  State<MessageStatusIcon> createState() => _MessageStatusIconState();
}

class _MessageStatusIconState extends State<MessageStatusIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _strokeCtrl;
  late final Animation<double> _strokeAnim;
  MessageStatus? _lastStatus;
  Timer? _revertTimer;

  @override
  void initState() {
    super.initState();
    _strokeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _strokeAnim = CurvedAnimation(parent: _strokeCtrl, curve: Curves.easeOut);
    _lastStatus = widget.status;
  }

  @override
  void dispose() {
    _revertTimer?.cancel();
    _strokeCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MessageStatusIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prev = oldWidget.status;
    final next = widget.status;

    // 仅在 sending → 成功/失败 时触发动画
    if (prev == MessageStatus.sending && next != MessageStatus.sending) {
      _playCompletion(next);
    }
    _lastStatus = next;
  }

  void _playCompletion(MessageStatus status) {
    _strokeCtrl.forward(from: 0);
    _revertTimer?.cancel();
    _revertTimer = Timer(
      status == MessageStatus.failed
          ? const Duration(milliseconds: 2000)
          : const Duration(milliseconds: 1200),
      () {
        if (mounted) setState(() {});
      },
    );
  }

  bool get _animating => _strokeCtrl.isAnimating || _strokeCtrl.isCompleted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = widget.status;

    // ── sending: 旋转进度环 ──
    if (status == MessageStatus.sending) {
      return const SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    // ── 刚完成: 播放描边动画 ──
    if (_animating && _lastStatus == MessageStatus.sending) {
      final isError = status == MessageStatus.failed;
      return StrokeIcon(
        size: 12,
        color: isError ? RefreshColors.error : RefreshColors.success,
        type: isError ? StrokeType.cross : StrokeType.check,
        animation: _strokeAnim,
        strokeWidth: 2.0,
      );
    }

    // ── 静态展示 ──
    return switch (status) {
      MessageStatus.sending => const SizedBox.shrink(), // unreachable
      MessageStatus.sent =>
        Icon(Icons.check, size: 12, color: theme.colorScheme.onSurfaceVariant),
      MessageStatus.delivered =>
        Icon(Icons.done_all, size: 12, color: theme.colorScheme.onSurfaceVariant),
      MessageStatus.read =>
        Icon(Icons.done_all, size: 12, color: theme.colorScheme.primary),
      MessageStatus.failed => GestureDetector(
        onTap: widget.onRetry,
        child: Icon(Icons.error_outline, size: 12, color: theme.colorScheme.error),
      ),
    };
  }
}
