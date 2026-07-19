// 启动页品牌 glyph —「双极光轨」与 AppIcon 同源的极简重绘。
//
// 视觉构图复用 `assets/icons/source/nebula_icon.svg` 的几何比例（rx/ry/stroke/
// rotation），通过 [CustomPaint] 在 Dart 侧实时绘制，避免热启动时依赖额外素材或
// 图片资源。颜色来自 [AppColors.seed] / [AppColors.aurora]，业务下游禁止硬编码
// 这两个常量（详见 `docs/material3-design.md` 暗色极光令牌层）。
//
// 适用于仅在 Dart 启动短暂窗口显示的场景（启动页）；完整 AppIcon / Adaptive Icon
// 由 `tools/generate_app_icon.py` 从 SVG 主稿生成。
import 'package:flutter/material.dart';

/// 双极光轨品牌 glyph — 与 AppIcon / Adaptive Icon 同源。
///
/// 使用 [AuroraOrbitPainter] 在 [CustomPaint] 中绘制两条倾斜椭圆轨道
/// （靛蓝紫 -26° + 极光青绿 +26°）与中心 bloom 光晕。
class AuroraOrbitGlyph extends StatelessWidget {
  /// [size]：glyph 边长（dp）；[indigo]：靛蓝紫（取自 [AppColors.seed]）；
  /// [aurora]：极光青绿（取自 [AppColors.aurora]）。
  const AuroraOrbitGlyph({
    super.key,
    required this.size,
    required this.indigo,
    required this.aurora,
  });

  /// glyph 边长（dp）。
  final double size;

  /// 靛蓝紫（取自 [AppColors.seed]）。
  final Color indigo;

  /// 极光青绿（取自 [AppColors.aurora]）。
  final Color aurora;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: AuroraOrbitPainter(indigo: indigo, aurora: aurora),
        ),
      ),
    );
  }
}

/// [AuroraOrbitGlyph] 的 [CustomPainter]，负责绘制两条极光轨道与中心 bloom。
class AuroraOrbitPainter extends CustomPainter {
  /// [indigo]：靛蓝紫轨道色；[aurora]：极光青绿轨道色。
  AuroraOrbitPainter({required this.indigo, required this.aurora});

  /// 靛蓝紫（取自 [AppColors.seed]）。
  final Color indigo;

  /// 极光青绿（取自 [AppColors.aurora]）。
  final Color aurora;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final cx = w / 2;
    final cy = w / 2;

    // 与 nebula_icon.svg 主稿保持比例一致的几何参数：
    // rx/ry/stroke 取 SVG 在 1024 画布上的归一化值，便于任意 size 复用。
    final rx = w * 0.3225;
    final ry = w * 0.1465;
    final stroke = w * 0.0762;
    final bloomR = w * 0.166;
    final coreR = w * 0.0156;
    final innerGlowR = w * 0.0352;

    // 中心 halo（极光青绿柔光），用来铺氛围。
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          aurora.withValues(alpha: 0.28),
          aurora.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: w / 2));
    canvas.drawCircle(Offset(cx, cy), w / 2, haloPaint);

    void drawOrbit(double angleDeg, Color baseColor, Color highlight) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(angleDeg * 3.14159265 / 180);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: rx * 2,
        height: ry * 2,
      );
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[highlight, baseColor],
        ).createShader(rect);
      canvas.drawOval(rect, ringPaint);
      canvas.restore();
    }

    // 靛蓝紫轨道（-26°）。
    drawOrbit(-26, indigo, Color.lerp(indigo, Colors.white, 0.45) ?? indigo);
    // 极光青绿轨道（+26°）。
    drawOrbit(26, aurora, Color.lerp(aurora, Colors.white, 0.55) ?? aurora);

    // 中心 bloom（多层径向）。
    final bloomPaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          Colors.white,
          aurora.withValues(alpha: 0.85),
          aurora.withValues(alpha: 0.45),
          aurora.withValues(alpha: 0.0),
        ],
        stops: const <double>[0.0, 0.22, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: bloomR));
    canvas.drawCircle(Offset(cx, cy), bloomR, bloomPaint);

    // 内部青绿晕 + 白色高光核心。
    canvas.drawCircle(
      Offset(cx, cy),
      innerGlowR,
      Paint()..color = aurora.withValues(alpha: 0.55),
    );
    canvas.drawCircle(Offset(cx, cy), coreR, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant AuroraOrbitPainter old) =>
      old.indigo != indigo || old.aurora != aurora;
}
