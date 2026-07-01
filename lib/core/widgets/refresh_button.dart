import 'package:flutter/material.dart';

/// 通用刷新按钮，带旋转动画。
///
/// 点击后旋转，等待 [onRefresh] Future 完成（成功或失败）后停止。
/// 旋转期间按钮禁用，防止重复点击。
///
/// [showBackground] 控制是否显示半透明背景容器，
/// AppBar action 传 `false`，悬浮按钮场景传 `true`。
class RefreshButton extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final double size;
  final Color? color;
  final String tooltip;
  final bool showBackground;

  const RefreshButton({
    super.key,
    required this.onRefresh,
    this.size = 20,
    this.color,
    this.tooltip = '刷新',
    this.showBackground = false,
  });

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onTap() async {
    if (_refreshing) return;
    _refreshing = true;
    _controller.repeat();
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        _refreshing = false;
        _controller.stop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final button = IconButton(
      style: widget.showBackground
          ? IconButton.styleFrom(
              backgroundColor: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.7),
            )
          : null,
      icon: Icon(
        Icons.refresh,
        size: widget.size,
        color: widget.color ?? theme.colorScheme.onSurfaceVariant,
      ),
      tooltip: widget.tooltip,
      onPressed: _refreshing ? null : _onTap,
    );

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.rotate(
          angle: _controller.value * 2 * 3.141592653589793,
          child: child,
        );
      },
      child: button,
    );
  }
}
