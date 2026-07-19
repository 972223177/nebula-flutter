import 'dart:async';

import 'package:flutter/material.dart';

import 'app_glow.dart';
import 'stroke_icon.dart';
import 'nebula_icon.dart';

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

  // M3 语义色: 直接使用 colorScheme,不再硬编码 hex
  Color _successColor(ThemeData t) => t.colorScheme.primary;
  Color _errorColor(ThemeData t) => t.colorScheme.error;

  static const _successDelay = Duration(milliseconds: 1500);
  static const _errorDelay = Duration(milliseconds: 2500);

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
      ok ? _successDelay : _errorDelay,
      () { if (mounted) setState(() => _result = null); },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = IconButton(
      style: widget.showBackground
          ? IconButton.styleFrom(
              // M3: 用 secondaryContainer 替代 hardcoded surfaceContainerHighest
              backgroundColor: theme.colorScheme.secondaryContainer,
              foregroundColor: theme.colorScheme.onSecondaryContainer,
            )
          : null,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _buildIcon(theme),
      ),
      tooltip: _loading ? '刷新中…' : widget.tooltip,
      onPressed: _loading ? null : _onTap,
    );
    // 桌面端悬浮刷新按钮：裹一层品牌主色光晕，暗色极光风格下强化悬浮层次。
    if (widget.showBackground) {
      return AppGlow(
        glowColor: theme.colorScheme.primary,
        opacity: 0.3,
        blur: 20,
        borderRadius: BorderRadius.circular(999),
        child: button,
      );
    }
    return button;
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
      final isOk = _result == RefreshResult.success;
      return StrokeIcon(
        key: ValueKey('result-${_result!.name}'),
        size: widget.size,
        color: isOk ? _successColor(theme) : _errorColor(theme),
        type: isOk ? StrokeType.check : StrokeType.cross,
        animation: _strokeAnim,
      );
    }
    return NebulaIcon(Icons.refresh,
        key: const ValueKey('idle'),
        size: widget.size,
        color: widget.color ?? theme.colorScheme.onSurfaceVariant);
  }
}
