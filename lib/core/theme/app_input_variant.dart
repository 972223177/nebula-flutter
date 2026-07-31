import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';

/// 输入框视觉变体工厂 — 按场景细分 [InputDecorationTheme]。
///
/// 设计的两个原则：
///
/// 1. **同源复用**：所有变体的边框/间距/圆角都从同一个 base theme 派生，
///    只在「填充 / 描边样式 / focus 视觉」三个维度上区分场景，避免每个
///    页面单独再写一份 `inputDecoration`。
///
/// 2. **暗色极光主场差异化**：dark mode 下不同场景的视觉语言不一样：
///    - **auth**（登录 / 注册）：`filled:false` + 下划线 + focus 加粗主色
///      下划线至 2dp（呼应「主品牌色贯穿」），让 Logo / 极光背景透出，
///      强化「沉浸输入」语义；
///    - 其他场景（chat / settings / search）：保留全局 filled 模式，
///      不强行差异化，避免视觉噪音。
///
/// **light 模式 auth 走基线**（filled 模式），与 M3 stock 行为一致：
/// 用户切换 light 时 auth 页不感知差异。
///
/// ## 用法
///
/// 在 auth 页面顶层用 `Theme(data: ...)` 局部注入：
///
/// ```dart
/// final theme = Theme.of(context);
/// final scheme = theme.colorScheme;
/// final variant = AppInputVariant.authIfDark(theme, scheme);
/// return Theme(
///   data: theme.copyWith(inputDecorationTheme: variant),
///   child: _buildLoginForm(...),
/// );
/// ```
abstract final class AppInputVariant {
  /// **auth 场景**（登录 / 注册页面）暗色变体：`filled:false` + 下划线
  /// + focus 时 2dp primary underline，呼应「主品牌色贯穿」。
  ///
  /// 视觉语言：
  /// - `filled: false`：留出 Logo / 极光背景透出，强化「沉浸输入」；
  /// - `border: UnderlineInputBorder`：未 focus 时单线 1dp 极淡 outline；
/// - `focusedBorder: UnderlineInputBorder(width: 2, color: primary)`：
///   focus 时加粗主色下划线至 2dp，呼应「主品牌色贯穿」语汇；
  /// - `labelStyle`：onSurface @ 70%；`floatingLabelStyle`：primary，
  ///   focus 时切换到 primary，与 underline 同源。
  /// - `contentPadding: horizontal:0, vertical: 16`：下划线场景下不需要左右
  ///   留白（underline 紧贴边缘视觉更利落），垂直保留 16dp 触摸舒适度。
  static InputDecorationTheme authDark(ColorScheme scheme) {
    return InputDecorationTheme(
      filled: false,
      fillColor: Colors.transparent,
      border: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
        borderSide: BorderSide(
          color: scheme.outline.withValues(alpha: 0.3),
        ),
      ),
      enabledBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
        borderSide: BorderSide(
          color: scheme.outline.withValues(alpha: 0.3),
        ),
      ),
      focusedBorder: UnderlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      labelStyle: TextStyle(
        color: scheme.onSurface.withValues(alpha: 0.7),
      ),
      floatingLabelStyle: TextStyle(color: scheme.primary),
      hintStyle: TextStyle(
        color: scheme.onSurface.withValues(alpha: 0.5),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.none,
        vertical: AppSpacing.lg,
      ),
      hoverColor: Colors.transparent,
    );
  }

  /// 根据 [theme] 亮度选择变体：
  /// - dark → [authDark]（filled:false + 下划线 + focus primary 2dp）
  /// - light → `null`（**调用方判 null 不注入**，沿用 ThemeData 基线）
  ///
  /// 用法推荐（按 null 跳过注入，零成本）：
  /// ```dart
  /// final theme = Theme.of(context);
  /// final variant = AppInputVariant.forBrightness(theme);
  /// final themed = variant == null
  ///     ? child
  ///     : Theme(data: theme.copyWith(inputDecorationTheme: variant), child: child);
  /// ```
  static InputDecorationTheme? forBrightness(ThemeData theme) {
    return theme.brightness == Brightness.dark
        ? authDark(theme.colorScheme)
        : null;
  }
}