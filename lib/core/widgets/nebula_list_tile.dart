import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';

/// 统一列表项组件 — 暗色极光风格下的 ListTile 增强封装。
///
/// **设计意图**（plan PR1B + plan 极光主题 C）：
/// - 取代项目里散落的 `Card(child: ListTile(...))` 模式。在暗色极光主场下，
///   `Card` 的 elevation/shadowColor/surfaceContainer 背景与极光语言割裂，
///   改为裸 [ListTile] + 可控的圆角归属（`isFirstInGroup`/`isLastInGroup`），
///   让相邻 ListTile 在视觉上构成一个分组。
/// - 内置 [InkWell] 涟漪 + [Material] 圆角遮罩，无需调用方再包。
/// - **软分组（plan 极光主题 C）**：通过 `groupColor` + 圆角归属形成
///   "分组容器"视觉，替代每行之间的硬分割线（[NebulaDivider]）。
///   一个分组共享底色 + 共享圆角，分组之间用 [AppSpacing.gap] 隔开，
///   与 Material 3 / iOS 现代列表语言对齐。
///
/// **圆角归属策略**（解决多 ListTile 一组场景）：
/// - `isFirstInGroup=true && isLastInGroup=true`：独立项，四周圆角；
/// - `isFirstInGroup=true`：顶部圆角、底部为 0（与下项衔接）；
/// - `isLastInGroup=true`：顶部为 0、底部圆角（与上项衔接）；
/// - 都为 false：顶部底部都为 0（组内中间项）。
///
/// **背景色 vs 分组色**（plan 极光主题 C）：
/// - `backgroundColor`：单 tile 整体背景色（默认透明），用于特殊 tile
///   独立背景（如 AI 助手 hero 卡片）。**不**建议用于"分组容器"。
/// - `groupColor`：分组容器底色（默认 null）。当 `groupColor != null` 时，
///   实际背景色 = `groupColor`，配合 `isFirstInGroup`/`isLastInGroup` 圆角
///   归属形成 M3 软分组。推荐用法：[sectionBg] 共享 helper（暗色下
///   [AuroraColors.onDeep] @ 6% 派生，light 下 `colorScheme.surfaceContainerLow`
///   @ [AppOpacity.surfaceScrim]），与 [NebulaGroup] 容器默认色保持一致。
/// - 两者都传时，`groupColor` 优先级更高（明确表达"分组容器"语义）。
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

  /// 单 tile 整体背景色（默认透明，浮在 Scaffold 底色上）。
  ///
  /// **不**建议用于"分组容器"语义——软分组请用 [groupColor]。当 [groupColor]
  /// 也被设置时，[groupColor] 优先级更高。
  final Color? backgroundColor;

  /// 分组容器底色（plan 极光主题 C 软分组）。
  ///
  /// 与 `isFirstInGroup`/`isLastInGroup` 圆角归属配合，多个相邻 ListTile
  /// 共享同一底色 + 顶部/底部圆角，形成 M3 软分组视觉，替代硬分割线
  /// （[NebulaDivider]）。推荐用法：[sectionBg] 共享 helper（暗色下
  /// [AuroraColors.onDeep] @ 6% 派生，light 下 `colorScheme.surfaceContainerLow`
  /// @ [AppOpacity.surfaceScrim]），与 [NebulaGroup] 容器默认色保持一致。
  ///
  /// **已弃用（Phase 14）**：分组底色 + 圆角归属 + 水平 margin 已抽取为
  /// [NebulaGroup] 容器组件。新代码请改用 `NebulaGroup` 包裹 tile 列表，
  /// 不再逐 tile 传 `groupColor`。字段暂时保留以保证迁移期编译通过。
  ///
  /// 例：
  /// ```dart
  /// // 5 个 tile 组成一组
  /// for (var i = 0; i < items.length; i++) {
  ///   NebulaListTile(
  ///     groupColor: sectionBg(context),
  ///     isFirstInGroup: i == 0,
  ///     isLastInGroup: i == items.length - 1,
  ///     ...
  ///   );
  /// }
  /// ```
  @Deprecated('Use NebulaGroup container instead. Migration target: Phase 14.')
  final Color? groupColor;

  /// 1px 极光描边色（默认 null，即无描边）。
  final Color? borderColor;

  /// 标题 tooltip 消息（桌面端 hover 显示全名，默认 null 即无 tooltip）。
  ///
  /// 设置后，[title] 将被 `Tooltip(message: titleTooltip)` 包裹。
  /// title 过长时请自行在 `Text(...)` 上设 `maxLines` + `overflow`（见
  /// `conversation_tile.dart` 示例），[NebulaListTile] 不接管文本截断。
  final String? titleTooltip;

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
    this.groupColor,
    this.borderColor,
    this.titleTooltip,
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

    final effectiveTitle = titleTooltip != null && title != null
        ? Tooltip(message: titleTooltip!, child: title!)
        : title;

    final tile = ListTile(
      leading: leading,
      title: effectiveTitle,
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

    // 软分组（plan 极光主题 C）：groupColor 优先于 backgroundColor。
    // 同时存在时，groupColor 表达"分组容器"语义更明确，覆盖 backgroundColor。
    final effectiveColor = groupColor ?? backgroundColor ?? Colors.transparent;

    return Material(
      color: effectiveColor,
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
