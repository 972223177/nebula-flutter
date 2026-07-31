import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';

/// 分组容器组件 — 接管多个相邻列表项的"软分组"视觉（圆角归属 + 固定底色 +
/// 水平 margin），替代原先散落在各调用方的 `Container` 包裹 + `groupColor` 着色。
///
/// 设计约束（Phase 14，与 [NebulaListTile] 软分组语义对齐）：
/// - 圆角背景：[sectionBg] 共享 helper，**不**暴露 `color` 参数，防止调用方传
///   任意颜色破坏视觉一致性（anti-footgun）。
///   - **暗色下**：`onDeep` @ 6% 派生，与极光场 [seedDeep] 协调
///   - **light 下**：`surfaceContainerLow` @ [AppOpacity.surfaceScrim] 派生
///   - 详见 [sectionBg] 文档
/// - 圆角只作用于背景 `Container` 的 `BoxDecoration`，用 `Container.clipBehavior`
///   裁切，**绝不**对外层 children 子树再做圆角裁剪——否则会裁掉 Slidable
///   动作面板（R1 红线）。
/// - 通过 [sectionBg] 间接消费 `AuroraColors.onDeep`（AppTheme 始终注册扩展），
///   与项目极光场主线保持视觉一致（phase 21 + P1+P2）。
///
/// 两种构造形态：
/// - [NebulaGroup]（`children`）：已知子项列表，**纯 [Column]、非虚拟化**，
///   适用于**有界、已知长度**的小分组（如设置页分段、按字母分组的段体）。
///   须放在可滚动父级（如外层 [ListView.builder]）内。
/// - [NebulaGroup.builder]（`itemCount` + `itemBuilder` + 可选 `controller` /
///   `padding` / `physics`）：内部为惰性 **`ListView.builder`**（虚拟化），
///   保留软分组外观的同时恢复 ListView 虚拟化。用于会话 / 群 / 好友请求 /
///   搜索结果 / 联系人等动态长列表，通常作为 [NebulaRefreshable] /
///   [NebulaRefreshable]（`EasyRefresh`）的 `child`。
///
/// 组间 gap（[AppSpacing.md]）由调用方在列表 item 之间插入，本组件自身不添加。
class NebulaGroup extends StatelessWidget {
  /// 已知子项列表（[NebulaGroup] 专享，与 [NebulaGroup.builder] 互斥）。
  final List<Widget> children;

  /// 子项数量（[NebulaGroup.builder] 专用）。
  final int? itemCount;

  /// 子项构建器（[NebulaGroup.builder] 专用）。
  final IndexedWidgetBuilder? itemBuilder;

  /// 列表滚动控制器（[NebulaGroup.builder] 专用）。
  final ScrollController? controller;

  /// 列表内边距（[NebulaGroup.builder] 专用）。
  final EdgeInsetsGeometry? padding;

  /// 列表滚动物理（[NebulaGroup.builder] 专用）。
  final ScrollPhysics? physics;

  final bool _virtualized;

  /// 用已知子项列表构造分组容器（**纯 Column、非虚拟化**，适用于有界小分组）。
  const NebulaGroup({super.key, required this.children})
      : itemCount = null,
        itemBuilder = null,
        controller = null,
        padding = null,
        physics = null,
        _virtualized = false;

  /// 用 `ListView.builder` 构造分组容器（**虚拟化**，适用于动态长列表）。
  ///
  /// 背景 [Container] 静态圆角，列表项惰性构建并滚动，保留软分组外观的同时
  /// 恢复 ListView 虚拟化，避免全量构建导致的卡顿/卡死。
  const NebulaGroup.builder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.controller,
    this.padding,
    this.physics,
  })  : children = const [],
        _virtualized = true;

  @override
  Widget build(BuildContext context) {
    // 暗色下走 onDeep@0.06 派生（与极光场 seedDeep 协调），light 保持
    // surfaceContainerLow @ surfaceScrim。详见 sectionBg 文档。
    final bg = sectionBg(context);
    final radius = BorderRadius.circular(AppSpacing.radiusMd);

    final child = _virtualized
        ? ListView.builder(
            controller: controller,
            padding: padding,
            physics: physics,
            itemCount: itemCount!,
            itemBuilder: itemBuilder!,
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );

    // Container 仅提供 margin；Material 提供底色 + 圆角裁剪 + InkWell 的
    // MaterialInkController，确保子树 InkWell 的 hover/splash 墨水被裁剪
    // 到圆角以内（Container(clipBehavior) 不控制 InkWell 墨水的绘制）。
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        type: MaterialType.card,
        child: child,
      ),
    );
  }
}
