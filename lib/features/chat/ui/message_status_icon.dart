import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/widgets/stroke_icon.dart';
import '../data/models/message_model.dart';

/// 消息状态图标，带描边动画。
///
/// ```
/// sending(旋转) ──→ sent/delivered/read(勾画 350ms) ──→ 停留 1.2s ──→ 静态图标
///               └──→ failed(叉画 350ms) ──→ 停留 2s ──→ 静态图标
/// ```
///
/// 动画仅当 `sending → 非sending` 时触发一次；
/// 若同时收到 delivery_ack 导致 sent→delivered，不重复触发。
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

  static const _successLight = Color(0xFF2E7D32);
  static const _successDark = Color(0xFF66BB6A);
  static const _errorLight = Color(0xFFC62828);
  static const _errorDark = Color(0xFFEF5350);

  Color _successColor(ThemeData t) =>
      t.brightness == Brightness.dark ? _successDark : _successLight;
  Color _errorColor(ThemeData t) =>
      t.brightness == Brightness.dark ? _errorDark : _errorLight;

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

    if (status == MessageStatus.sending) {
      return const SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    if (_animating && _lastStatus == MessageStatus.sending) {
      final isError = status == MessageStatus.failed;
      return StrokeIcon(
        size: 12,
        color: isError ? _errorColor(theme) : _successColor(theme),
        type: isError ? StrokeType.cross : StrokeType.check,
        animation: _strokeAnim,
        strokeWidth: 2.0,
      );
    }

    return switch (status) {
      MessageStatus.sending => const SizedBox.shrink(),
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
