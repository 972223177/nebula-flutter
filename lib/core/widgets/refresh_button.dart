import 'dart:async';

import 'package:flutter/material.dart';

import 'stroke_icon.dart';

/// 刷新按钮动画颜色常量。
abstract final class RefreshColors {
  static const Color success = Color(0xFF4CAF50); // Material Green 500
  static const Color error = Color(0xFFF44336); // Material Red 500
  static const Duration successDelay = Duration(milliseconds: 1500);
  static const Duration errorDelay = Duration(milliseconds: 2500);
}

/// 刷新按钮。
///
/// ```
/// idle ──tap──→ loading(进度环) ──true──→ ✓(画勾,1.5s) ──→ idle
///                                └─false──→ ✕(画叉,2.5s) ──→ idle
/// ```
class RefreshButton extends StatefulWidget {
  final Future<bool> Function() onRefresh;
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
  bool _loading = false;
  RefreshResult? _result;
  Timer? _autoRevertTimer;
  late final AnimationController _strokeCtrl;
  late final Animation<double> _strokeAnim;

  @override
  void initState() {
    super.initState();
    _strokeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _strokeAnim = CurvedAnimation(parent: _strokeCtrl, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _autoRevertTimer?.cancel();
    _strokeCtrl.dispose();
    super.dispose();
  }

  Future<void> _onTap() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _result = null;
    });
    final ok = await widget.onRefresh();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _result = ok ? RefreshResult.success : RefreshResult.error;
    });
    _strokeCtrl.forward(from: 0);
    _autoRevertTimer?.cancel();
    _autoRevertTimer = Timer(
      ok ? RefreshColors.successDelay : RefreshColors.errorDelay,
      () { if (mounted) setState(() => _result = null); },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      style: widget.showBackground
          ? IconButton.styleFrom(
              backgroundColor: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.7),
            )
          : null,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _buildIcon(theme),
      ),
      tooltip: _loading ? '刷新中…' : widget.tooltip,
      onPressed: _loading ? null : _onTap,
    );
  }

  Widget _buildIcon(ThemeData theme) {
    if (_loading) {
      return SizedBox(
        key: const ValueKey('loading'),
        width: widget.size - 2,
        height: widget.size - 2,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: widget.color ?? theme.colorScheme.primary,
        ),
      );
    }
    if (_result != null) {
      return StrokeIcon(
        key: ValueKey('result-${_result!.name}'),
        size: widget.size,
        color: _result == RefreshResult.success
            ? RefreshColors.success
            : RefreshColors.error,
        type: _result == RefreshResult.success ? StrokeType.check : StrokeType.cross,
        animation: _strokeAnim,
      );
    }
    return Icon(Icons.refresh,
        key: const ValueKey('idle'),
        size: widget.size,
        color: widget.color ?? theme.colorScheme.onSurfaceVariant);
  }
}
