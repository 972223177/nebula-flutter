import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 操作结果，驱动动画类型。
enum RefreshResult { success, error }

/// 描边绘制类型。
enum StrokeType { check, cross }

/// 逐笔描边动画图标。
///
/// 通过 [animation] 驱动绘制进度（0→1），常用于刷新/发送完成后的视觉反馈。
///
/// ```dart
/// StrokeIcon(
///   size: 14,
///   color: colorScheme.primary,
///   type: StrokeType.check,
///   animation: _controller,
/// )
/// ```
class StrokeIcon extends StatelessWidget {
  final double size;
  final Color color;
  final StrokeType type;
  final Animation<double> animation;
  final double strokeWidth;

  const StrokeIcon({
    super.key,
    required this.size,
    required this.color,
    required this.type,
    required this.animation,
    this.strokeWidth = 2.2,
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
            strokeWidth: strokeWidth,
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
  final StrokeType type;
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

    if (type == StrokeType.check) {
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
