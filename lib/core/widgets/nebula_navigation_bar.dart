import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 极光选中态底部导航栏 — 包装 M3 [NavigationBar] 并在选中项内绘制
/// aurora 渐变 pill（从 `home_page._AuroraTabPill` 抽取，D-13-03）。
///
/// 设计定位：dumb 组件，仅暴露 `currentIndex` / `onDestinationSelected` /
/// `destinations`，**不**耦合 GoRouter（[StatefulNavigationShell] 切换逻辑
/// 留在调用页级）。选中 pill 的渐变取自 [AuroraColors.auroraGradient]
/// 主题扩展，消除 `home_page` 中 `AppColors.auroraGradient` 的死令牌硬编码；
/// 光晕取自 [ElevationTokens.glow]，与发送按钮 / CTA 视觉同源。
///
/// 视觉规格（与 `_AuroraTabPill` 同款）：64×32 / 圆角 16dp pill 包裹 20dp
/// 白色 Icon；暗色极光主场下 pill 即为选中指示符，替代 M3 stock indicator。
class NebulaNavigationBar extends StatelessWidget {
  /// 当前选中索引（透传至 [NavigationBar.selectedIndex]）。
  final int currentIndex;

  /// 选中目标回调（透传至 [NavigationBar.onDestinationSelected]）。
  final void Function(int) onDestinationSelected;

  /// 目标项列表（透传至 [NavigationBar.destinations]）。
  final List<NavigationDestination> destinations;

  /// 中间槽的浮起内容（可选）。
  ///
  /// 提供时组件会把 [destinations] 中 [centerIndex] 项的图标替换为
  /// 透明占位（仅占位保等宽），并在该槽上方叠加 [centerItem]——
  /// 由调用方（feature 侧）提供带品牌样式的按钮，core 不感知业务。
  final Widget? centerItem;

  /// 中间槽索引（默认 1，即 3 槽布局的中间位）。
  final int centerIndex;

  /// [centerItem] 相对栏顶的上浮距离（0 = 完全落在栏内）。
  final double centerLift;

  const NebulaNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.centerItem,
    this.centerIndex = 1,
    this.centerLift = 0,
  });

  @override
  Widget build(BuildContext context) {
    final center = centerItem;
    // 无浮起项：保持原行为（直接透传）。
    if (center == null) {
      return NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: onDestinationSelected,
        destinations: destinations,
      );
    }

    // 中间槽替换为透明占位：仅隐藏 icon（等宽槽位保留），**保留 label**——
    // 浮起圆钮落在图标槽、label 仍显示在圆钮下方，可发现性更好。
    final slots = <NavigationDestination>[
      for (var i = 0; i < destinations.length; i++)
        if (i == centerIndex)
          NavigationDestination(
            icon: const SizedBox.shrink(),
            selectedIcon: const SizedBox.shrink(),
            label: destinations[i].label,
            tooltip: destinations[i].tooltip,
          )
        else
          destinations[i],
    ];

    return Stack(
      // 浮起项允许超出栏体上边界（不裁剪）。
      clipBehavior: Clip.none,
      children: [
        NavigationBar(
          selectedIndex: currentIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: slots,
        ),
        // 圆钮对齐 M3 图标槽（而非栏中心），避免遮挡下方 label；
        // centerLift 让圆钮进一步上浮出栏体形成「浮起」层次。
        Positioned(
          left: 0,
          right: 0,
          top: _iconSlotTop - centerLift,
          child: Center(child: center),
        ),
      ],
    );
  }

  /// 图标槽顶部偏移（M3 [NavigationBar] 高 80、图标指示器区 12..44，
  /// 约 52dp 的中心圆钮居中对齐图标区时的顶部位置）。
  static const double _iconSlotTop = 2;
}

/// 暗色极光主场 tab 选中态 pill — aurora 渐变 + 主色 glow（D-13-03 抽取源）。
///
/// 64×32 / 圆角 16dp pill 包裹 20dp 白色 Icon；渐变取自
/// `Theme.of(context).extension<AuroraColors>()?.auroraGradient`，光晕取自
/// [ElevationTokens.glow]，与 `NebulaNavigationBar` / `_HomeCreateCta` / 发送按钮
/// 视觉同源，强化暗色极光视觉语汇。
///
/// 作为 [NavigationDestination.selectedIcon] 使用，故为公开组件。
class NebulaTabPill extends StatelessWidget {
  /// 包裹在 pill 内的图标。
  final IconData icon;

  const NebulaTabPill({super.key, required this.icon});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 渐变取 AuroraColors 扩展；未注入时回落到主色实色渐变（phase12 令牌，
    // 不写死 hex），避免空渐变导致 pill 不可见。
    final aurora =
        Theme.of(context).extension<AuroraColors>()?.auroraGradient ??
            LinearGradient(colors: <Color>[scheme.primary, scheme.primary]);
    return Container(
      width: 64,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: aurora,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        // 选中态光晕：与发送按钮同款 aurora glow（窄 pill 适配，blur 略小）。
        boxShadow: context.elevationTokens.glow(
          Theme.of(context).extension<AuroraColors>()?.aurora ??
              Theme.of(context).colorScheme.primary,
          opacity: 0.4,
          blur: 12,
        ),
      ),
      // 白色 Icon 在 aurora 渐变（亮色三段）上对比度稳定（不像 onPrimary
      // 在暗色极光主题下是深紫）。
      child: NebulaIcon.semantic(icon, AppIconSemanticSize.small, color: Colors.white),
    );
  }
}
