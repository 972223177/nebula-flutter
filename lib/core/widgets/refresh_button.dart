import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 刷新结果，由 ViewModel 的 refresh() 返回，驱动按钮动画。
enum RefreshResult { success, error }

/// M3 风格刷新按钮，动画由 ViewModel 返回值驱动。
///
/// ```
/// idle ──tap──→ loading ──true──→ ✓勾画(1.5s) ──→ idle
///                         └─false──→ ✕勾画(2.5s) ──→ idle
/// ```
///
/// [onRefresh] 返回 `true` 时播放勾号描边动画，`false` 时播放叉号。
///
/// [showBackground] 为 `true` 时叠加半透明圆形容器，适合悬浮场景。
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
  late final AnimationController _strokeController;
  late final Animation<double> _strokeAnim;

  @override
  void initState() {
    super.initState();
    _strokeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _strokeAnim = CurvedAnimation(
      parent: _strokeController,
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _autoRevertTimer?.cancel();
    _strokeController.dispose();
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
    _strokeController.forward(from: 0);
    _autoRevertTimer?.cancel();
    _autoRevertTimer = Timer(
      ok ? const Duration(milliseconds: 1500) : const Duration(milliseconds: 2500),
      () {
        if (mounted) setState(() => _result = null);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: _buildIcon(theme),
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
      return _StrokeIcon(
        key: ValueKey('result-${_result!.name}'),
        size: widget.size,
        color: _result == RefreshResult.success
            ? theme.colorScheme.tertiary
            : theme.colorScheme.error,
        type: _result == RefreshResult.success ? _StrokeType.check : _StrokeType.cross,
        animation: _strokeAnim,
      );
    }
    return Icon(
      Icons.refresh,
      key: const ValueKey('idle'),
      size: widget.size,
      color: widget.color ?? theme.colorScheme.onSurfaceVariant,
    );
  }
}

// ── Stroke drawing ──

enum _StrokeType { check, cross }

class _StrokeIcon extends StatelessWidget {
  final double size;
  final Color color;
  final _StrokeType type;
  final Animation<double> animation;

  const _StrokeIcon({
    super.key,
    required this.size,
    required this.color,
    required this.type,
    required this.animation,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, child) => CustomPaint(
          painter: _StrokePainter(
            progress: animation.value,
            color: color,
            type: type,
            strokeWidth: 2.2,
          ),
          size: Size(size, size),
        ),
      ),
    );
  }
}

class _StrokePainter extends CustomPainter {
  final double progress;
  final Color color;
  final _StrokeType type;
  final double strokeWidth;

  _StrokePainter({
    required this.progress,
    required this.color,
    required this.type,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final m = strokeWidth;
    final w = s.width - m * 2;
    final h = s.height - m * 2;
    final o = Offset(m, m);

    if (type == _StrokeType.check) {
      _drawCheck(canvas, paint, o, w, h);
    } else {
      _drawCross(canvas, paint, o, w, h);
    }
  }

  void _drawCheck(Canvas c, Paint p, Offset o, double w, double h) {
    final path = Path()
      ..moveTo(o.dx + w * 0.1, o.dy + h * 0.55)
      ..lineTo(o.dx + w * 0.42, o.dy + h * 0.85)
      ..lineTo(o.dx + w * 0.92, o.dy + h * 0.15);
    final metric = path.computeMetrics().first;
    c.drawPath(metric.extractPath(0, metric.length * progress), p);
  }

  void _drawCross(Canvas c, Paint p, Offset o, double w, double h) {
    final inset = w * 0.18;
    final p1 = Path()
      ..moveTo(o.dx + inset, o.dy + inset)
      ..lineTo(o.dx + w - inset, o.dy + h - inset);
    final p2 = Path()
      ..moveTo(o.dx + w - inset, o.dy + inset)
      ..lineTo(o.dx + inset, o.dy + h - inset);
    final total = p1.computeMetrics().first.length + p2.computeMetrics().first.length;
    final drawn = progress * total;
    if (drawn > 0) {
      final m1 = p1.computeMetrics().first;
      final g1 = math.min(drawn, m1.length);
      c.drawPath(m1.extractPath(0, g1), p);
      if (drawn > m1.length) {
        final m2 = p2.computeMetrics().first;
        c.drawPath(m2.extractPath(0, drawn - m1.length), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter old) => old.progress != progress;
}
