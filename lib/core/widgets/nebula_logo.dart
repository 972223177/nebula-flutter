import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 极光 Logo 块（Nebula Chat 品牌标识视觉单元）。
///
/// 100×100 圆角方块：以 [AuroraColors.auroraGradient] 为渐变底、
/// [AppElevation.glow] 取 [AuroraColors.aurora] 作柔光晕，中心放置
/// 聊天气泡图标。渐变与光晕自动随 light/dark 主题切换（取自
/// [AuroraColors] 扩展，不硬编码 [AppColors] 死令牌，符合 INJECT-05）。
///
/// 注意：本组件**不含**「Nebula Chat」文字——品牌文本由调用方（如
/// `login_page`）保留在 Logo 块下方，保持现状结构。
class NebulaLogo extends StatelessWidget {
  /// 可选边长覆盖（默认 100×100）。
  final double? size;

  /// 中心图标（默认聊天气泡描边）。
  final IconData icon;

  /// 中心图标尺寸（默认 52）。
  final double iconSize;

  const NebulaLogo({
    super.key,
    this.size,
    this.icon = Icons.chat_bubble_outline,
    this.iconSize = 52,
  });

  @override
  Widget build(BuildContext context) {
    final aurora = Theme.of(context).extension<AuroraColors>()!;
    final side = size ?? 100;
    return Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: aurora.auroraGradient,
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        boxShadow: AppElevation.glow(
          aurora.aurora,
          opacity: 0.5,
          blur: 36,
          spread: -4,
          offset: const Offset(0, 10),
        ),
      ),
      child: Icon(
        icon,
        size: iconSize * (side / 100),
        color: Colors.white,
      ),
    );
  }
}
