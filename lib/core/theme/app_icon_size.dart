/// 语义图标尺寸枚举（THEME-04）。
enum AppIconSemanticSize {
  /// 微缩（角标 / 极小指示）。
  micro,

  /// 小（列表项内辅助图标）。
  small,

  /// 中（标准图标按钮）。
  medium,

  /// 大（AppBar / 底部导航图标）。
  large,
}

/// 图标尺寸令牌（THEME-04）。
///
/// 薄壳复用 M3 图标尺寸阶梯（12/16/20/24/28/32/40），消除业务层散落的
/// `size: 24` 字面量。语义映射 [fromSemantic] 将交互语义稳定绑定到具体尺寸。
abstract final class AppIconSize {
  /// 微缩（12dp）。
  static const double xxs = 12;

  /// 小（16dp）。
  static const double xs = 16;

  /// 小+（20dp）。
  static const double sm = 20;

  /// 中（24dp，标准图标）。
  static const double md = 24;

  /// 大（28dp，AppBar / 底部导航）。
  static const double lg = 28;

  /// 特大（32dp）。
  static const double xl = 32;

  /// 超大（40dp）。
  static const double xxl = 40;

  /// 语义尺寸 → 具体 dp。
  static double fromSemantic(AppIconSemanticSize size) => switch (size) {
        AppIconSemanticSize.micro => xxs,
        AppIconSemanticSize.small => sm,
        AppIconSemanticSize.medium => md,
        AppIconSemanticSize.large => lg,
      };
}
