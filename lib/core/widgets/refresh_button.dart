import 'package:flutter/material.dart';

/// M3 风格刷新按钮：idle ↔ loading。
///
/// 点击后进入 loading（进度环），等待 [onRefresh] Future 完成后回到 idle。
/// 不自行判断成功/失败——按项目 MVN 规则，错误由 ViewModel 层通过
/// TopNotification / state.errorMessage 向用户展示。
///
/// [showBackground] 为 `true` 时叠加半透明圆形容器，适合悬浮场景。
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

class _RefreshButtonState extends State<RefreshButton> {
  bool _loading = false;

  Future<void> _onTap() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: _loading
          ? SizedBox(
              key: const ValueKey('loading'),
              width: widget.size - 2,
              height: widget.size - 2,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: widget.color ?? theme.colorScheme.primary,
              ),
            )
          : Icon(
              Icons.refresh,
              key: const ValueKey('idle'),
              size: widget.size,
              color: widget.color ?? theme.colorScheme.onSurfaceVariant,
            ),
    );

    return IconButton(
      style: widget.showBackground
          ? IconButton.styleFrom(
              backgroundColor: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.7),
            )
          : null,
      icon: icon,
      tooltip: _loading ? '刷新中…' : widget.tooltip,
      onPressed: _loading ? null : _onTap,
    );
  }
}
