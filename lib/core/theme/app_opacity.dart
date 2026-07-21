/// 不透明度令牌（THEME-05）。
///
/// 集中管理重复出现的 alpha 语义值，避免业务层散落 `withValues(alpha: 0.x)`
/// 字面量。取值依据 Material 3 交互状态语义（hover / pressed / disabled /
/// focus）与本项目极光主场视觉（drawer / surface scrim）。
abstract final class AppOpacity {
  /// 悬停态叠加透明度。
  static const double hover = 0.08;

  /// 按压态叠加透明度。
  static const double pressed = 0.12;

  /// 禁用态透明度。
  static const double disabled = 0.38;

  /// 抽屉遮罩透明度。
  static const double drawerScrim = 0.5;

  /// 聚焦态叠加透明度。
  static const double focus = 0.12;

  /// 表层 scrim 透明度（面板浮于背景层时的微弱透出）。
  static const double surfaceScrim = 0.4;
}
