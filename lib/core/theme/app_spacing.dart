import 'package:flutter/material.dart';

/// 全局间距常量 — 严格遵循 Material 3 设计规范。
///
/// 基础间距令牌（4dp 网格）：
/// - `none` 0
/// - `xs` 4   — 紧密元素之间
/// - `sm` 8   — 列表项内边距、按钮内边距
/// - `md` 12  — 卡片内边距、复合组件间距
/// - `lg` 16  — 标准容器内边距、表单字段
/// - `xl` 24  — 区域分隔、Dialog/SnackBar 容器
/// - `xxl` 32 — 大区域分隔、页面水平边距
/// - `xxxl` 48 — 启动屏 logo 下方、重大分隔
/// - `huge` 64 — 极端分隔（很少使用）
///
/// 触摸目标（Material 3 强制）：
/// - `touchTarget` 48 — 所有可点击元素最小高度
/// - `textButtonHeight` 40 — 文字按钮高度
/// - `fabSize` 56 — FAB 标准尺寸
/// - `fabExtendedHeight` 56 — 扩展 FAB
///
/// 形状令牌（Material 3 corner family）：
  /// - `radiusXxs` 2  — 极细描边、指示条
  /// - `radiusXs` 4   — 标签、Tag
  /// - `radiusSm` 8   — Chip、小型按钮
/// - `radiusMd` 12  — Card、Dialog 输入框
/// - `radiusLg` 16  — FAB、Sheet
/// - `radiusXl` 28  — Dialog、Modal Bottom Sheet
/// - `radiusFull` 999 — 完全圆角（头像、胶囊按钮）
abstract final class AppSpacing {
  // ── 基础间距（4dp 网格） ──
  static const double none = 0;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
  static const double huge = 64;

  // ── 半 token（基础间距不足时的紧凑派生态，4dp 网格内不再细分）──
  // 主要用于 badge / chip 的垂直 padding 等「xs 之半」场景。
  // 历史原因：原 inline `AppSpacing.xs / 2` 与 `AppSpacing.xs - 1` 散落
  // 多处；统一为命名 token 便于未来微调。
  static const double spacingHalf = 2;
  static const double spacingThird = 3;

  // ── 触摸目标 ──
  static const double touchTarget = 48;
  static const double textButtonHeight = 40;
  static const double fabSize = 56;
  static const double fabMiniSize = 40;

  /// 对话框 / 底部弹窗内按钮统一最小尺寸（64×40，符合 M3 触摸目标）。
  static const Size dialogButtonMinSize = Size(64, textButtonHeight);

  // ── 形状令牌 ──
  static const double radiusXxs = 2;
  static const double radiusXs = 4;
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusXl = 28;

  /// 完全圆角（999dp，胶囊 / 头像 / 全圆角按钮）。
  static const double radiusFull = 999;

  // ── 常用复合内边距 ──

  /// 列表项水平内边距（M3 ListTile 标准）
  static const double listHorizontal = lg;

  /// 列表项垂直内边距（M3 ListTile 紧凑）
  static const double listVertical = sm;

  /// 卡片外边距
  static const EdgeInsets cardMargin =
      EdgeInsets.symmetric(horizontal: md, vertical: xs);

  /// 页面水平内边距
  static const EdgeInsets pageHorizontal =
      EdgeInsets.symmetric(horizontal: xl);

  /// 页面通用内边距
  static const EdgeInsets page =
      EdgeInsets.symmetric(horizontal: lg, vertical: md);

  /// 表单字段内边距
  static const EdgeInsets formField =
      EdgeInsets.symmetric(horizontal: lg, vertical: md);

  /// AppBar 内边距
  static const EdgeInsets appBar =
      EdgeInsets.symmetric(horizontal: lg, vertical: sm);

  /// Dialog 内容内边距
  static const EdgeInsets dialogContent =
      EdgeInsets.fromLTRB(xl, none, xl, xl);

  /// SnackBar / Banner 内边距
  static const EdgeInsets snackBar =
      EdgeInsets.symmetric(horizontal: lg, vertical: md);

  // ── AlertDialog 复合 padding（M3 默认几何的 token 化）──
  // 6 个 dialog（5 个 model_management + FirstAuthDialog）原硬编码
  // `EdgeInsets.fromLTRB(24,24,24,16)` / `(24,0,24,24)` 等数字，
  // 是 Material Design AlertDialog 默认 padding 的字面重复。
  // token 化后所有调用统一指向同一组常量，未来调整几何只改一处。
  // 24dp horizontal 是 M3 AlertDialog 的 inset；40dp 是 dialogTheme
  // insetPadding 水平方向。

  /// AlertDialog insetPadding（弹窗与屏幕边的最小间距）。
  static const EdgeInsets alertDialogInset =
      EdgeInsets.symmetric(horizontal: 40, vertical: xl);

  /// AlertDialog titlePadding（M3 标准）。
  static const EdgeInsets alertDialogTitle =
      EdgeInsets.fromLTRB(xl, xl, xl, lg);

  /// AlertDialog contentPadding（标题存在时的 M3 标准）。
  static const EdgeInsets alertDialogContent =
      EdgeInsets.fromLTRB(xl, none, xl, xl);

  /// AlertDialog actionsPadding（M3 标准）。
  static const EdgeInsets alertDialogActions =
      EdgeInsets.fromLTRB(sm, none, xl, xl);

  /// 列表项底部内边距
  static const EdgeInsets listItem =
      EdgeInsets.symmetric(horizontal: lg, vertical: sm);

  /// 区块分隔间距
  static const SizedBox gapXs = SizedBox(height: xs, width: xs);
  static const SizedBox gapSm = SizedBox(height: sm, width: sm);
  static const SizedBox gapMd = SizedBox(height: md, width: md);
  static const SizedBox gapLg = SizedBox(height: lg, width: lg);
  static const SizedBox gapXl = SizedBox(height: xl, width: xl);
  static const SizedBox gapXxl = SizedBox(height: xxl, width: xxl);
}
