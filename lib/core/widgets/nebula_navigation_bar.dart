import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 极光选中态底部导航栏 — 包装 M3 [NavigationBar] 并在选中项内绘制
/// aurora 渐变 pill（从 `home_page._AuroraTabPill` 抽取，D-13-03）。
///
/// 设计定位：dumb 组件，仅暴露 `currentIndex` / `onDestinationSelected` /
/// `destinations`，**不**耦合 GoRouter（[StatefulNavigationShell] 切换逻辑
/// 留在调用页级）。选中 pill 的渐变取自 [AuroraColors.auroraGradient]
/// 主题扩展，消除 `home_page` 中 `AppColors.auroraGradient` 的死令牌硬编码；
/// 光晕取自 [AppElevation.glow]，与发送按钮 / CTA 视觉同源。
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

  const NebulaNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  @override
  Widget build(BuildContext context) {
    // 选中项的 `selectedIcon` 由调用方传 [NebulaTabPill] 实现 aurora pill；
    // 本组件只负责包装 NavigationBar 并透明透传三个 dumb 参数。
    return NavigationBar(
      selectedIndex: currentIndex,
      onDestinationSelected: onDestinationSelected,
      destinations: destinations,
    );
  }
}

/// 暗色极光主场 tab 选中态 pill — aurora 渐变 + 主色 glow（D-13-03 抽取源）。
///
/// 64×32 / 圆角 16dp pill 包裹 20dp 白色 Icon；渐变取自
/// `Theme.of(context).extension<AuroraColors>()?.auroraGradient`，光晕取自
/// [AppElevation.glow]，与 `NebulaNavigationBar` / `_HomeCreateCta` / 发送按钮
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
        boxShadow: AppElevation.glow(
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
