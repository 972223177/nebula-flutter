import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 暗色极光主场统一分隔线 — 极光渐变 1px hairline。
///
/// 与 `AppTheme.appBarBottomHairline()`（AppBar 底部）、drawer 右圆角、
/// 弹窗 hairline 同源：`auroraGradient` 三色（5B5BD6 → 7B5CF0 → 00B8A9）
/// 水平铺开，强化"主品牌色贯穿"视觉语汇。
///
/// **使用场景**：`ListView.separated(separatorBuilder: (_, _) => NebulaDivider())`，
/// 替代 stock M3 `Divider`（16dp left padding + outlineVariant 灰线），让列表
/// 在暗色极光主场下保持视觉同源。
///
/// **设计权衡**：
/// - `padding.left` 默认 `AppSpacing.md`（16dp），与 [NebulaListTile] 的
///   `contentPadding.horizontal` 一致，hairline 从 leading icon 右边缘开始。
/// - `padding.right` 默认 0，让 hairline 横贯到 right edge（呼应 AppBar 底部 hairline）。
/// - `height` 默认 1dp（与 stock M3 Divider 一致），auroraGradient 在 1dp 内仍
///   可区分三色（hairline 视觉效果而非色块）。
///
/// **不接管任何返回 / 路由行为**：纯视觉装饰，与 7dbdf7f / 31c4099 / 871af10 /
/// 3af0715 已建立的返回链路完全解耦。
class NebulaDivider extends StatelessWidget {
  /// 高度（dp）。默认 1dp。
  final double height;

  /// 内边距（控制 hairline 起点和终点）。
  final EdgeInsetsGeometry padding;

  /// 渐变色（默认 auroraGradient 三色）。
  final List<Color> colors;

  const NebulaDivider({
    super.key,
    this.height = 1,
    this.padding = const EdgeInsets.only(left: AppSpacingValues.md),
    this.colors = AppColors.auroraGradient,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
        ),
      ),
    );
  }
}

/// 间距令牌常量（与 `app_spacing.dart` 保持一致以避免循环导入）。
///
/// 仅 `NebulaDivider` 默认 padding 使用，避免在 divider 文件导入 spacing.dart
/// 形成间接依赖链。
abstract final class AppSpacingValues {
  AppSpacingValues._();

  /// 标准列表项水平内边距（16dp），与 NebulaListTile.contentPadding 一致。
  static const double md = 16;
}
