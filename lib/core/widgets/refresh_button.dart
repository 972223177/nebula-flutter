import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 刷新按钮状态机。
enum _RefreshState { idle, loading, success, error }

/// M3 风格刷新按钮，success/error 带描边绘制动画。
///
/// ```
/// idle ──tap──→ loading ──ok──→ success(✓勾画) ──1.5s──→ idle
///                         └─fail─→ error(✕勾画) ──2.5s──→ idle
/// ```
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

class _RefreshButtonState extends State<RefreshButton>
    with SingleTickerProviderStateMixin {
  _RefreshState _state = _RefreshState.idle;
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
    if (_state != _RefreshState.idle) return;
    setState(() => _state = _RefreshState.loading);
    try {
      await widget.onRefresh();
      if (!mounted) return;
      setState(() => _state = _RefreshState.success);
      _strokeController.forward(from: 0);
    } catch (_) {
      if (!mounted) return;
      setState(() => _state = _RefreshState.error);
      _strokeController.forward(from: 0);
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
    final disabled = _state == _RefreshState.loading;

    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (_state) {
        _RefreshState.idle => Icon(
            Icons.refresh,
            key: const ValueKey('idle'),
            size: widget.size,
            color: widget.color ?? theme.colorScheme.onSurfaceVariant,
          ),
        _RefreshState.loading => SizedBox(
            key: const ValueKey('loading'),
            width: widget.size - 2,
            height: widget.size - 2,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: widget.color ?? theme.colorScheme.primary,
            ),
          ),
        _RefreshState.success => _StrokeIcon(
            key: const ValueKey('success'),
            size: widget.size,
            color: theme.colorScheme.tertiary,
            type: _StrokeType.check,
            animation: _strokeAnim,
          ),
        _RefreshState.error => _StrokeIcon(
            key: const ValueKey('error'),
            size: widget.size,
            color: theme.colorScheme.error,
            type: _StrokeType.cross,
            animation: _strokeAnim,
          ),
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
      tooltip: _state == _RefreshState.loading ? '刷新中…' : widget.tooltip,
      onPressed: disabled ? null : _onTap,
    );

    return button;
  }
}

// ── Stroke drawing types ──

enum _StrokeType { check, cross }

/// 描边绘制动画：勾号/叉号一笔笔画出。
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

    final margin = strokeWidth;
    final w = s.width - margin * 2;
    final h = s.height - margin * 2;

    if (type == _StrokeType.check) {
      _drawCheck(canvas, paint, Offset(margin, margin), w, h);
    } else {
      _drawCross(canvas, paint, Offset(margin, margin), w, h);
    }
  }

  void _drawCheck(Canvas c, Paint p, Offset o, double w, double h) {
    // 经典勾号: 左下 → 中偏右 → 右上
    final start = Offset(o.dx + w * 0.1, o.dy + h * 0.55);
    final mid = Offset(o.dx + w * 0.42, o.dy + h * 0.85);
    final end = Offset(o.dx + w * 0.92, o.dy + h * 0.15);

    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(mid.dx, mid.dy)
      ..lineTo(end.dx, end.dy);

    final metric = path.computeMetrics().first;
    final drawn = metric.extractPath(0, metric.length * progress);
    c.drawPath(drawn, p);
  }

  void _drawCross(Canvas c, Paint p, Offset o, double w, double h) {
    final inset = w * 0.18;
    final topLeft = Offset(o.dx + inset, o.dy + inset);
    final bottomRight = Offset(o.dx + w - inset, o.dy + h - inset);
    final topRight = Offset(o.dx + w - inset, o.dy + inset);
    final bottomLeft = Offset(o.dx + inset, o.dy + h - inset);

    // 第一笔：左上 → 右下
    final p1 = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy);
    // 第二笔：右上 → 左下
    final p2 = Path()
      ..moveTo(topRight.dx, topRight.dy)
      ..lineTo(bottomLeft.dx, bottomLeft.dy);

    final total = p1.computeMetrics().first.length +
        p2.computeMetrics().first.length;
    final drawn = progress * total;

    if (drawn > 0) {
      final metric1 = p1.computeMetrics().first;
      final len1 = metric1.length;
      final draw1 = math.min(drawn, len1);
      c.drawPath(metric1.extractPath(0, draw1), p);

      if (drawn > len1) {
        final metric2 = p2.computeMetrics().first;
        final draw2 = drawn - len1;
        c.drawPath(metric2.extractPath(0, draw2), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter old) => old.progress != progress;
}
