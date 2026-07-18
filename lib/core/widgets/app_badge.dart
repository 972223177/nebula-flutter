import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_elevation.dart';
import '../theme/app_shape.dart';
import '../theme/app_spacing.dart';

/// 暗色极光品牌徽标 — 数字胶囊（独立 widget）或红点（依附 child）。
///
/// **复用 conversation_tile.dart:178 的现有未读胶囊视觉**（plan PR2 ①）：
/// primary 实色底 + 12dp 圆角 + primary glow + onPrimary labelSmall 粗体，
/// 让所有未读提示视觉同源，呼应「主品牌色贯穿」语汇。
///
/// **两种用法**：
/// 1. `AppBadge.count(3)` 独立数字胶囊，用于 ListTile.title 末尾紧跟的「3」徽章。
/// 2. `AppBadge.dot(child: Icon(Icons.menu))` 红点 + 依附 child，替换 M3 stock
///    `Badge(child: Icon(...))`，暗色极光下统一视觉。
///
/// **设计权衡**：
/// - 数字胶囊 `padding = EdgeInsets.symmetric(horizontal: 8, vertical: 2)`，
///   与原 conversation_tile 一致；`99+` 截断由调用方处理（不在组件内做条件
///   判断，保持纯视觉组件语义）。
/// - 红点固定 6×6 圆形，error 色实色 + 0.45 opacity glow，与数字胶囊区分
///   「精确未读数」vs「待读存在」两档语义（前者是数字，后者是提示）。
/// - 不接管 hitTest：与 stock M3 Badge 行为一致，红点不可点击。
class AppBadge extends StatelessWidget {
  /// 数字胶囊数字（count > 0 时显示，0 或负数不渲染）。
  final int count;

  /// 红点模式（无数字，仅视觉提示）。
  final bool isDot;

  /// 依附的 child（仅 dot 模式生效，数字胶囊忽略此参数）。
  final Widget? child;

  /// 自定义颜色（默认 primary，red 0.45 glow；dot 模式默认 error）。
  final Color? colorOverride;

  const AppBadge.count(
    this.count, {
    super.key,
    this.colorOverride,
  })  : isDot = false,
        child = null;

  const AppBadge.dot({
    super.key,
    this.child,
    this.colorOverride,
  })  : count = 0,
        isDot = true;

  @override
  Widget build(BuildContext context) {
    // 数字胶囊模式：count <= 0 不渲染（不显示「0」徽章）。
    if (!isDot && count <= 0) return const SizedBox.shrink();

    if (isDot) {
      return _DotBadge(
        colorOverride: colorOverride,
        child: child,
      );
    }
    return _CountBadge(
      count: count,
      colorOverride: colorOverride,
    );
  }
}

/// 数字胶囊实现：8dp 水平 / 2dp 垂直 padding，12dp 圆角，primary 实色底
/// + primary glow，onPrimary labelSmall bold。
class _CountBadge extends StatelessWidget {
  final int count;
  final Color? colorOverride;

  const _CountBadge({required this.count, this.colorOverride});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final color = colorOverride ?? scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppShape.medium),
        boxShadow: AppElevation.glow(color, opacity: 0.45, blur: 14),
      ),
      child: Text(
        count >= 99 ? '99+' : '$count',
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onPrimary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

/// 红点实现：6×6 圆形实色 + glow，stack 在 child 右上角（与 stock M3 Badge
/// 视觉位置一致）。无 child 时渲染独立红点。
class _DotBadge extends StatelessWidget {
  final Widget? child;
  final Color? colorOverride;

  const _DotBadge({this.colorOverride, this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = colorOverride ?? scheme.error;
    final dot = Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: AppElevation.glow(color, opacity: 0.45, blur: 6),
      ),
    );

    if (child == null) return dot;

    // Stack 在 child 右上角（M3 stock Badge 默认 alignment）。
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topRight,
      children: [
        child!,
        Positioned(
          right: 0,
          top: 0,
          child: dot,
        ),
      ],
    );
  }
}

/// 备用：未读提示的 `colorOverride` 工厂（保留但未启用，预留未来改色需求）。
/// 例如：AI 助手未读用 tertiary（青绿），普通消息未读用 primary（默认）。
class AppBadgeColors {
  AppBadgeColors._();
  static const Color aurora = AppColors.aurora;
}
