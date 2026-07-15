import 'package:flutter/material.dart';

/// 品牌色板 — 暗色极光 / Glow 视觉体系。
///
/// 主 seed 选用电光靛蓝紫 `#5B5BD6`（刻意区别于 Material 官方默认紫
/// `#6750A4`，避免"烂大街"的 Material 默认质感）；互补强调色极光青绿
/// `#00B8A9` 用于 glow 渐变与 tertiary 派生。
///
/// 设计铁律：本文件仅作为 `ColorScheme.fromSeed` 的 seed 来源与 glow
/// 渲染的语义色参考。**下游所有组件一律通过 `ColorScheme` 语义色取色，
/// 禁止硬编码本文件常量**（详见 `docs/material3-design.md` 禁用清单）。
abstract final class AppColors {
  /// 主品牌色（M3 seed），电光靛蓝紫。
  static const Color seed = Color(0xFF5B5BD6);

  /// 深紫底（启动屏 / 沉浸式 surface 场景）。
  ///
  /// 不跟随系统亮度切换：与 Android `launch_background_color` (#1A1545) 同源，
  /// 让「Android 系统 splash → Flutter splash」两段过渡保持视觉一致；
  /// 同时 splash 处于 Flutter 早期 init 窗口，避开
  /// `MediaQuery.platformBrightnessOf` 在第一帧前未稳定的空白态。
  /// 见 `assets/icons/source/nebula_icon.svg` 的渐变起点同色。
  static const Color seedDeep = Color(0xFF1A1545);

  /// 互补强调色（极光青绿），用于 glow 渐变 / tertiary 派生。
  static const Color aurora = Color(0xFF00B8A9);

  /// [aurora] 上的对比前景色（on-tertiary / 极光主色上的文字与图标）。
  ///
  /// 仅允许在主题层（[AppTheme]）作为 `onTertiary` 取色点引用；
  /// 下游组件一律走 `ColorScheme.onTertiary`，**禁止**在业务 widget 硬编码。
  static const Color onAurora = Color(0xFF00201D);

  /// 极光渐变（主色 → 亮紫 → 青绿），用于 glow 背景与按钮高光。
  static const List<Color> auroraGradient = <Color>[
    Color(0xFF5B5BD6),
    Color(0xFF7B5CF0),
    Color(0xFF00B8A9),
  ];

  /// 语义强调扩展色（独立于 ColorScheme，供 badge / 状态点使用）。
  static const Color success = Color(0xFF3DDC84);
  static const Color warning = Color(0xFFFFB74D);
  static const Color info = Color(0xFF4FC3F7);
  static const Color danger = Color(0xFFF0656A);

  /// 由 [seed] 派生完整 [ColorScheme]（亮 / 暗）。
  static ColorScheme scheme(Brightness brightness) => ColorScheme.fromSeed(
        seedColor: seed,
        brightness: brightness,
      );
}
