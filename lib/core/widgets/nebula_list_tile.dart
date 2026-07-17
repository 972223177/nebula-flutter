import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// 统一列表项组件 — 暗色极光风格下的 ListTile 增强封装。
///
/// **设计意图**（plan PR1B）：
/// - 取代项目里散落的 `Card(child: ListTile(...))` 模式。在暗色极光主场下，
///   `Card` 的 elevation/shadowColor/surfaceContainer 背景与极光语言割裂，
///   改为裸 [ListTile] + 可控的圆角归属（`isFirstInGroup`/`isLastInGroup`），
///   让相邻 ListTile 在视觉上构成一个分组（共用圆角、外部分隔线）。
/// - 内置 [InkWell] 涟漪 + [Material] 圆角遮罩，无需调用方再包。
///
/// **圆角归属策略**（解决多 ListTile 一组场景）：
/// - `isFirstInGroup=true && isLastInGroup=true`：独立项，四周圆角；
/// - `isFirstInGroup=true`：顶部圆角、底部为 0（与下项衔接）；
/// - `isLastInGroup=true`：顶部为 0、底部圆角（与上项衔接）；
/// - 都为 false：顶部底部都为 0（组内中间项，配合外层 InheritedGroupDecoration）。
///
/// **与 ListTileTheme 关系**：本组件**显式指定 shape**，不依赖
/// `AppTheme.listTileTheme.shape`，避免 light / dark 模式下圆角冲突。
///
/// **不接管任何返回 / 路由行为**：onTap / onLongPress 回调由调用方控制，
/// 无 Navigator / PopScope / RouteAware 副作用。
class NebulaListTile extends StatelessWidget {
  /// leading 区域（通常为头像 / 图标）。
  final Widget? leading;

  /// 标题文本或自定义 widget。
  final Widget? title;

  /// 副标题文本或自定义 widget。
  final Widget? subtitle;

  /// trailing 区域（通常为时间 / 角标 / 箭头）。
  final Widget? trailing;

  /// 单击回调。
  final VoidCallback? onTap;

  /// 长按回调。
  final VoidCallback? onLongPress;

  /// 是否为分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 是否为分组末项（底部带圆角）。
  final bool isLastInGroup;

  /// 水平内边距。
  final double? contentHPadding;

  /// 垂直内边距。
  final double? contentVPadding;

  /// 是否启用 [InkWell] 涟漪（默认 true；卡片化场景可设 false）。
  final bool enableInkWell;

  /// 整体背景色（默认透明，浮在 Scaffold 底色上）。
  final Color? backgroundColor;

  /// 1px 极光描边色（默认 null，即无描边）。
  final Color? borderColor;

  const NebulaListTile({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
    this.contentHPadding,
    this.contentVPadding,
    this.enableInkWell = true,
    this.backgroundColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.only(
      topLeft: isFirstInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      topRight: isFirstInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomLeft: isLastInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomRight: isLastInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
    );

    final tile = ListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      contentPadding: EdgeInsets.symmetric(
        horizontal: contentHPadding ?? AppSpacing.listHorizontal,
        vertical: contentVPadding ?? AppSpacing.listVertical,
      ),
    );

    final inner = enableInkWell && (onTap != null || onLongPress != null)
        ? InkWell(onTap: onTap, onLongPress: onLongPress, child: tile)
        : tile;

    return Material(
      color: backgroundColor ?? Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: borderColor != null
            ? BorderSide(color: borderColor!, width: 1)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: inner,
    );
  }
}
