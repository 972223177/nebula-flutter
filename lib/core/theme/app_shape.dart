import 'package:nebula_flutter/core/theme/app_spacing.dart';

/// 圆角令牌（THEME-02）。
///
/// 薄壳复用 [AppSpacing] 的形状令牌，仅对「需语义命名」的圆角做一层只读
/// 壳（dialog / sheet / drawer / tabPill），消除业务层散落的
/// `BorderRadius.circular(28)` / `999` 字面量。所有数值均来自 [AppSpacing]，
/// 不重复硬编码。
abstract final class AppShape {
  /// 小圆角（Chip / 小型按钮）。
  static const double small = AppSpacing.radiusSm;

  /// 中圆角（Card / Dialog 输入框）。
  static const double medium = AppSpacing.radiusMd;

  /// 大圆角（FAB / Sheet / 通用容器）。
  static const double large = AppSpacing.radiusLg;

  /// 弹窗圆角（28dp）。
  static const double dialog = AppSpacing.radiusXl;

  /// 底部 sheet 圆角（28dp）。
  static const double sheet = AppSpacing.radiusXl;

  /// 抽屉圆角（28dp）。
  static const double drawer = AppSpacing.radiusXl;

  /// 胶囊 / 全圆角（头像、胶囊按钮），满圆角。
  static const double tabPill = AppSpacing.radiusFull;
}
