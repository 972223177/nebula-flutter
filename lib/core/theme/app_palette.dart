import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';

/// 品牌调色板（主题缝 / THEME-SEAM）。
///
/// 将「明暗」与「品牌色族」解耦：[AppTheme] 由 `(Brightness, AppPalette)` 构建，
/// 亮度决定明 / 暗，调色板决定品牌 seed / 强调色（accent）/ 深底 / 语义状态色。
///
/// 当前仅 [AppPalette.aurora] 一套，与既有 [AppColors] **完全等价**（直接复用其
/// 常量，单一事实源、零漂移）。后续 phase 可新增调色板（如 [AppPalette.sunset]、
/// 或用户自选强调色）实现换肤——消费方一律经 [ColorScheme] 与 [AuroraColors]
/// 扩展取色，无需为换肤改动任何业务组件。
@immutable
class AppPalette {
  /// 稳定 id（用于 SharedPreferences 持久化）。
  final String id;

  /// 主品牌色（M3 seed）。
  final Color seed;

  /// 互补强调色（即极光青绿，作 tertiary / accent）。
  final Color accent;

  /// [accent] 上的对比前景色。
  final Color onAccent;

  /// 深紫底（沉浸式 surface / 启动场景）。
  final Color seedDeep;

  /// 深底之上主前景。
  final Color onDeep;

  /// 深底之上次级前景。
  final Color onDeepMuted;

  /// 暗色主场弹窗 / 底部 sheet 遮罩。
  final Color barrierDark;

  /// 语义状态色（badge / 状态点）。
  final Color success;
  final Color warning;
  final Color info;
  final Color danger;

  const AppPalette({
    required this.id,
    required this.seed,
    required this.accent,
    required this.onAccent,
    required this.seedDeep,
    required this.onDeep,
    required this.onDeepMuted,
    required this.barrierDark,
    required this.success,
    required this.warning,
    required this.info,
    required this.danger,
  });

  /// 默认调色板（电光靛蓝紫 + 极光青绿），与 [AppColors] 完全等价。
  ///
  /// 直接复用 [AppColors] 常量，单一事实源、零漂移。
  static const AppPalette aurora = AppPalette(
    id: 'aurora',
    seed: AppColors.seed,
    accent: AppColors.aurora,
    onAccent: AppColors.onAurora,
    seedDeep: AppColors.seedDeep,
    onDeep: AppColors.onDeep,
    onDeepMuted: AppColors.onDeepMuted,
    barrierDark: AppColors.barrierDark,
    success: AppColors.success,
    warning: AppColors.warning,
    info: AppColors.info,
    danger: AppColors.danger,
  );

  /// 全部已注册调色板（供设置页 / 后续换肤 phase 枚举）。
  static const List<AppPalette> values = <AppPalette>[aurora];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppPalette && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
