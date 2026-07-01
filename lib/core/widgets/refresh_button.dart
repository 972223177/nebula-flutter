import 'dart:async';

import 'package:flutter/material.dart';

/// 刷新按钮状态机。
enum _RefreshState { idle, loading, success, error }

/// M3 风格刷新按钮。
///
/// ```
/// idle ──tap──→ loading ──ok──→ success ──1.5s──→ idle
///                         └─fail─→ error  ──2.5s──→ idle
/// ```
///
/// 状态切换使用 [AnimatedSwitcher] 平滑过渡，loading 环取自 [CircularProgressIndicator]。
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
  _RefreshState _state = _RefreshState.idle;
  Timer? _autoRevertTimer;

  @override
  void dispose() {
    _autoRevertTimer?.cancel();
    super.dispose();
  }

  Future<void> _onTap() async {
    if (_state != _RefreshState.idle) return;
    setState(() => _state = _RefreshState.loading);
    try {
      await widget.onRefresh();
      if (!mounted) return;
      setState(() => _state = _RefreshState.success);
    } catch (_) {
      if (!mounted) return;
      setState(() => _state = _RefreshState.error);
    } finally {
      _autoRevertTimer?.cancel();
      _autoRevertTimer = Timer(
        _state == _RefreshState.success
            ? const Duration(milliseconds: 1500)
            : const Duration(milliseconds: 2500),
        () {
          if (mounted) setState(() => _state = _RefreshState.idle);
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled =
        _state != _RefreshState.idle || _state == _RefreshState.loading;

    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: switch (_state) {
        _RefreshState.idle => Icon(Icons.refresh,
            key: const ValueKey('idle'),
            size: widget.size,
            color: widget.color ?? theme.colorScheme.onSurfaceVariant),
        _RefreshState.loading => SizedBox(
            key: const ValueKey('loading'),
            width: widget.size - 2,
            height: widget.size - 2,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: widget.color ?? theme.colorScheme.primary,
            ),
          ),
        _RefreshState.success => Icon(Icons.check,
            key: const ValueKey('success'),
            size: widget.size,
            color: theme.colorScheme.tertiary),
        _RefreshState.error => Icon(Icons.close,
            key: const ValueKey('error'),
            size: widget.size,
            color: theme.colorScheme.error),
      },
    );

    final button = IconButton(
      style: widget.showBackground
          ? IconButton.styleFrom(
              backgroundColor: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.7),
            )
          : null,
      icon: icon,
      tooltip:
          _state == _RefreshState.loading ? '刷新中…' : widget.tooltip,
      onPressed: disabled ? null : _onTap,
    );

    return button;
  }
}
