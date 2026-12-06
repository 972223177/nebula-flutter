import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';

/// 品牌调色板（主题缝 / THEME-SEAM）。
///
/// 将「明暗」与「品牌色族」解耦：[AppTheme] 由 `(Brightness, AppPalette)` 构建，
/// 亮度决定明 / 暗，调色板决定品牌 seed / 强调色（accent）/ 深底 / 语义状态色。
///
/// 现有 4 套：默认 [AppPalette.aurora]（电光靛蓝紫 + 极光青绿，与既有
/// [AppColors] 常量等价）+ 3 套低饱和色板 [graphite] / [ink] / [moss]。
/// 全部 `background` 共享 [AppColors.background] 中性墨底——换肤只换品牌色族，
/// 不换页面底色（否则启动链 / 原生底色无法跟随，见 [background] 注释）。
///
/// 消费方一律经 [ColorScheme] 与 [AuroraColors] 扩展取色，无需为换肤改动
/// 任何业务组件。
@immutable
class AppPalette {
  /// 稳定 id（用于 SharedPreferences 持久化）。
  final String id;

  /// 用户可见名称（设置页「主题色」列表与副标题）。
  final String label;

  /// 暗色主场中性背景（页面底 / 面板底 / 启动底）。
  ///
  /// **所有调色板共享同一值** [AppColors.background]：换肤不换底色。
  /// 与 [seedDeep]（品牌深底）分工见 [AppColors.background] 文档。
  final Color background;

  /// 主品牌色（M3 seed）。
  final Color seed;

  /// 互补强调色（即极光青绿，作 tertiary / accent）。
  final Color accent;

  /// [accent] 上的对比前景色。
  final Color onAccent;

  /// 品牌深底（气泡渐变收敛端 / 光晕 / 启动 glyph 等品牌场景）。
  ///
  /// **不再**用作页面 / 面板背景——背景一律走 [background]。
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
    required this.label,
    required this.background,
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
  /// 品牌色常量直接复用 [AppColors]，单一事实源、零漂移。
  static const AppPalette aurora = AppPalette(
    id: 'aurora',
    label: '极光',
    background: AppColors.background,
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

  /// 石墨 — 中性深灰 + 冷灰强调（最少色彩倾向，适合长时间阅读 / 专注）。
  static const AppPalette graphite = AppPalette(
    id: 'graphite',
    label: '石墨',
    background: AppColors.background,
    seed: Color(0xFF6B7280),
    accent: Color(0xFFAEB8C2),
    onAccent: Color(0xFF14181C),
    seedDeep: Color(0xFF17191C),
    onDeep: Color(0xFFF2F4F6),
    onDeepMuted: Color(0xB3F2F4F6),
    barrierDark: AppColors.barrierDark,
    success: AppColors.success,
    warning: AppColors.warning,
    info: AppColors.info,
    danger: AppColors.danger,
  );

  /// 墨蓝 — 藏青 + 灰蓝强调（偏冷的商务感，保留一点海军蓝辨识度）。
  static const AppPalette ink = AppPalette(
    id: 'ink',
    label: '墨蓝',
    background: AppColors.background,
    seed: Color(0xFF3D5C80),
    accent: Color(0xFF8FB0D1),
    onAccent: Color(0xFF0B1220),
    seedDeep: Color(0xFF121A24),
    onDeep: Color(0xFFEEF3F8),
    onDeepMuted: Color(0xB3EEF3F8),
    barrierDark: AppColors.barrierDark,
    success: AppColors.success,
    warning: AppColors.warning,
    info: AppColors.info,
    danger: AppColors.danger,
  );

  /// 苔绿 — 墨绿灰 + 苔绿强调（自然系低饱和，与极光青绿同属冷绿家族）。
  static const AppPalette moss = AppPalette(
    id: 'moss',
    label: '苔绿',
    background: AppColors.background,
    seed: Color(0xFF4A6355),
    accent: Color(0xFFA3C4A8),
    onAccent: Color(0xFF0D1511),
    seedDeep: Color(0xFF131A16),
    onDeep: Color(0xFFF0F5F1),
    onDeepMuted: Color(0xB3F0F5F1),
    barrierDark: AppColors.barrierDark,
    success: AppColors.success,
    warning: AppColors.warning,
    info: AppColors.info,
    danger: AppColors.danger,
  );

  /// 全部已注册调色板（设置页「主题色」枚举顺序 = 品牌默认在前）。
  static const List<AppPalette> values = <AppPalette>[
    aurora,
    graphite,
    ink,
    moss,
  ];

  /// 按 [id] 查找调色板；未知 id 返回 `null`（调用方自行回退默认值）。
  static AppPalette? byId(String id) {
    for (final palette in values) {
      if (palette.id == id) return palette;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppPalette && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
