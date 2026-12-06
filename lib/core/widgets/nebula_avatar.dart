import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_opacity.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';

/// 头像 + primary glow 唯一来源（CORE-08）。
///
/// 统一承载暗色极光主场「焦点头像」的**品牌主色外发光**与可选**右下角在线点**，
/// 替代散落在业务页的 `Container(shape: BoxShape.circle) + 手写 glow` 私有实现。
///
/// - 外发光取自 [ElevationTokens.glow]（默认品牌主色 `ColorScheme.primary`，
///   不在此硬编码；hero 大头像用 [glowSpread]=0 让光晕真正外扩）。
/// - 在线点颜色来自 [AuroraColors.presence] token（CORE-08 统一在线绿点色），
///   杜绝 `AppColors.success` 硬编码。
/// - 本组件**不** import `AppColors`：品牌色一律经 [AuroraColors] 扩展取用。
class NebulaAvatar extends StatelessWidget {
  /// 头像半径（含 glow 外框尺寸，与旧 `CircleAvatar.radius` 语义一致）。
  final double radius;

  /// 初始字母头像文字（优先于 [imageProvider] 当其为 null 时）。
  final String? initials;

  /// 头像图片源（优先于 [initials]）；为 null 时回退到 [initials] 文字。
  final ImageProvider? imageProvider;

  /// 头像底色（默认 `ColorScheme.primaryContainer`）。
  final Color? backgroundColor;

  /// 文字 / 图标前景色（默认 `ColorScheme.onPrimaryContainer`）。
  final Color? foregroundColor;

  /// 初始字母文字样式（默认跟随 `CircleAvatar` 内置主题文字样式）。
  final TextStyle? textStyle;

  /// 是否显示右下角在线点（CORE-08）。为 `false` 时不渲染。
  final bool presence;

  /// 在线点颜色（CORE-08）：默认取自 [AuroraColors.presence] token。
  final Color? presenceColor;

  /// 外发光模糊半径（默认 16，大 hero 头像可调大）。
  final double glowBlur;

  /// 外发光强度（默认 0.28）。
  final double glowOpacity;

  /// 外发光扩散量（默认 -6；hero 大头像用 0 让光晕外扩）。
  final double glowSpread;

  const NebulaAvatar({
    super.key,
    required this.radius,
    this.initials,
    this.imageProvider,
    this.backgroundColor,
    this.foregroundColor,
    this.textStyle,
    this.presence = false,
    this.presenceColor,
    this.glowBlur = 16,
    this.glowOpacity = 0.28,
    this.glowSpread = -6,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final aurora = Theme.of(context).extension<AuroraColors>();
    final dotColor = presenceColor ?? aurora?.presence ?? scheme.primary;
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor ?? scheme.primaryContainer,
      foregroundColor: foregroundColor ?? scheme.onPrimaryContainer,
      backgroundImage: imageProvider,
      // 无 initials（占位 / 过渡态 / 名称缺失）时渲染空白头像，不显示 '?'。
      child: imageProvider == null && initials != null
          ? Text(initials!, style: textStyle)
          : null,
    );
    final glowed = RepaintBoundary(
      // PERF-09：头像 + boxShadow 静态内容包 RepaintBoundary——列表滚动时
      // 头像 layer 缓存复用，不再每帧重绘 boxShadow 模糊（blur 14-22 是 GPU
      // 绘制成本）。头像内容（emoji/首字母）静态，仅在真正变化时重绘；
      // presence 在线点变化也只重绘 dot 层，不波及头像 shadow 层。
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: context.elevationTokens.glow(
            scheme.primary,
            opacity: glowOpacity,
            blur: glowBlur,
            spread: glowSpread,
          ),
        ),
        child: avatar,
      ),
    );
    if (!presence) return glowed;
    return Stack(
      alignment: Alignment.center,
      children: [
        glowed,
        Positioned(
          right: radius * 0.06,
          bottom: radius * 0.06,
          child: RepaintBoundary(
            child: NebulaPresenceDot(color: dotColor, radius: radius * 0.28),
          ),
        ),
      ],
    );
  }
}

/// 右下角在线点（CORE-08 私有子组件）。
///
/// 颜色由 token 控制（[NebulaAvatar.presenceColor] → [AuroraColors.presence]），
/// 不在此硬编码十六进制。边框用 [AppOpacity] 控制描边强度。
class NebulaPresenceDot extends StatelessWidget {
  /// 在线点颜色（来自 token）。
  final Color color;

  /// 在线点半径（通常取头像半径的 ~0.28）。
  final double radius;

  const NebulaPresenceDot({super.key, required this.color, required this.radius});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(
          color: scheme.surface.withValues(alpha: AppOpacity.focus),
          width: radius * 0.28,
        ),
      ),
    );
  }
}
