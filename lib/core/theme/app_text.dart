import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_typography.dart';

/// 语义字号枚举（THEME-03）。
enum AppTextSemanticSize {
  /// 微缩（标签 / 极细说明）。
  micro,

  /// 小（label）。
  small,

  /// 正文（body）。
  body,

  /// 标题（title）。
  title,
}

/// 文本样式令牌（THEME-03）。
///
/// 薄壳复用 [AppTypography.build] 得到的 M3 TextTheme，不重复定义任何
/// TextStyle；语义化 getter（link / error / muted / labelStyle）以品牌 /
/// 语义色复写，避免业务层散落 `TextStyle(color: AppColors.aurora, ...)`。
///
/// **禁止硬编码 fontSize**：所有字号经 [AppTypography.build] 派生，缩放
/// （textScaler）与安全区域一致。
class AppText {
  final ColorScheme scheme;
  final Brightness brightness;

  const AppText(this.scheme, this.brightness);

  /// 正文字号（bodyMedium）。
  TextStyle get body =>
      AppTypography.build(scheme, brightness).bodyMedium ?? const TextStyle();

  /// 标签字号（labelMedium）。
  TextStyle get label =>
      AppTypography.build(scheme, brightness).labelMedium ?? const TextStyle();

  /// 标题字号（titleMedium）。
  TextStyle get title =>
      AppTypography.build(scheme, brightness).titleMedium ?? const TextStyle();

  /// 大标题字号（titleLarge）。
  TextStyle get titleLarge =>
      AppTypography.build(scheme, brightness).titleLarge ?? const TextStyle();

  /// 链接样式（极光强调色）。
  ///
  /// 取 `colorScheme.tertiary`（主题层已注入当前调色板的 accent），
  /// 不写死品牌常量，换肤后自动跟随。
  static TextStyle link(ColorScheme scheme) =>
      (AppTypography.build(scheme, scheme.brightness).bodyMedium ??
              const TextStyle())
          .copyWith(color: scheme.tertiary);

  /// 错误样式（scheme.error）。
  static TextStyle error(ColorScheme scheme) =>
      (AppTypography.build(scheme, scheme.brightness).bodyMedium ??
              const TextStyle())
          .copyWith(color: scheme.error);

  /// 弱化文本（scheme.onSurfaceVariant）。
  static TextStyle muted(ColorScheme scheme) =>
      (AppTypography.build(scheme, scheme.brightness).bodyMedium ??
              const TextStyle())
          .copyWith(color: scheme.onSurfaceVariant);

  /// 标签样式（labelMedium）。
  static TextStyle labelStyle(ColorScheme scheme) =>
      AppTypography.build(scheme, scheme.brightness).labelMedium ??
      const TextStyle();

  /// 语义字号 → TextStyle。
  static TextStyle textStyle(
    AppTextSemanticSize size,
    ColorScheme scheme,
    Brightness brightness,
  ) {
    final base = AppTypography.build(scheme, brightness);
    return switch (size) {
      AppTextSemanticSize.micro => base.labelSmall ?? const TextStyle(),
      AppTextSemanticSize.small => base.labelMedium ?? const TextStyle(),
      AppTextSemanticSize.body => base.bodyMedium ?? const TextStyle(),
      AppTextSemanticSize.title => base.titleMedium ?? const TextStyle(),
    };
  }
}
