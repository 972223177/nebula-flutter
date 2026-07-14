import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// 字体令牌 — Space Grotesk（标题 / display，几何科技感）+ Manrope（正文，可读）。
///
/// 标题走 Space Grotesk 以建立区别于 Inter 默认质感的品牌辨识度；
/// 正文走 Manrope 保证长文本（聊天消息 / AI 回复）可读性。
abstract final class AppTypography {
  /// 标题 / 展示字体族名（需直接引用时使用）。
  static const String displayFamily = 'Space Grotesk';

  /// 正文字体族名。
  static const String bodyFamily = 'Manrope';

  /// 构建完整 [TextTheme]：标题 Space Grotesk，正文 Manrope。
  static TextTheme build(ColorScheme scheme, Brightness brightness) {
    final base = GoogleFonts.spaceGroteskTextTheme(
      ThemeData(brightness: brightness, colorScheme: scheme).textTheme,
    ).apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
      decorationColor: scheme.onSurface,
    );
    final body = GoogleFonts.manropeTextTheme(base);
    return base.copyWith(
      bodyLarge: body.bodyLarge,
      bodyMedium: body.bodyMedium,
      bodySmall: body.bodySmall,
      labelLarge: body.labelLarge,
      labelMedium: body.labelMedium,
      labelSmall: body.labelSmall,
    );
  }
}
