import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 暗色极光主场的公共 AppBar（dumb 透明顶栏，THEME-01 / CORE-APPBAR）。
///
/// **设计意图**：
/// - 透明背景让 [NebulaScaffold] 的极光渐变底（[NebulaBackground]）贯通顶栏，
///   与 `extendBodyBehindAppBar` 协同形成玻璃感（沿用 `AppBarTheme` 透明约定）；
/// - 标题色走 [AuroraColors.aurora] 扩展（`Theme.of(context)
///   `.extension<AuroraColors>()`?.aurora），light/dark 自动切换，不硬编码
///   `AppColors.*`（符合 INJECT-05「业务禁 import app_colors」）；
/// - leading / actions 经 [AppIconSize]（令牌化尺寸）+ [AppOpacity]（令牌化
///   透明度）统一，消除业务页散落的 `size:` / `withValues` 字面量。
///
/// **dumb 约束（D-13-01）**：本组件**不**自带 1px 下边线（hairline），亦不接收
/// `scrollOffset`。hairline 仍由 [NebulaScaffold] 依据 body 滚动 offset 注入
/// （`_AppBarWithHairline`）。脱离 [NebulaScaffold]（dialog / 子页）使用时自然
/// 无 hairline，符合「不接管返回/路由、仅视觉装饰」原则。
///
/// 业务页应 import 本组件替代散落的 stock `AppBar`（迁移见 13-07），
/// 无需每张页重复配透明背景 + aurora 标题。
class NebulaAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// 左侧控件（通常为返回/菜单按钮）。
  final Widget? leading;

  /// 标题内容；为 [String] 时自动以 [AuroraColors.aurora] 着色。
  final Widget? title;

  /// 右侧操作控件列表（图标按钮等）。
  final List<Widget>? actions;

  /// 标题是否居中（沿用 `AppBarTheme.centerTitle` 默认 true，可显式覆盖）。
  final bool? centerTitle;

  /// 标题文本（与 [title] 二选一；[title] 优先）。
  final String? titleText;

  /// 是否自动隐去 leading（如首屏无返回）。
  final bool automaticallyImplyLeading;

  /// 工具栏高度（默认 64，与 `AppBarTheme.toolbarHeight` 一致）。
  final double? toolbarHeight;

  /// 底部扩展 widget（如 TabBar）。注意：**不**用于 hairline（D-13-01）。
  final PreferredSizeWidget? bottom;

  /// 是否强制透明背景（默认 true：顶栏透明，让 [NebulaScaffold] 极光渐变底
  /// 贯通；为 false 时 background 回落 AppBar 主题默认）。
  final bool forceTransparent;

  const NebulaAppBar({
    super.key,
    this.leading,
    this.title,
    this.actions,
    this.centerTitle,
    this.titleText,
    this.automaticallyImplyLeading = true,
    this.toolbarHeight = 64,
    this.bottom,
    this.forceTransparent = true,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight((toolbarHeight ?? 64) + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final aurora = Theme.of(context).extension<AuroraColors>()?.aurora;
    // leading/actions 图标尺寸走 AppBar 令牌（AppIconSize.lg = 28dp），
    // 颜色回落 aurora，统一落到 IconTheme 上，保证裸 IconButton / 文本控件
    // 都遵循令牌，消除业务层散落的 `size:` / `Colors.x` 字面量。
    final iconTheme = IconTheme.of(context).copyWith(
      size: AppIconSize.lg,
      color: aurora,
    );

    return IconTheme(
      data: iconTheme,
      child: AppBar(
        leading: leading,
        automaticallyImplyLeading: automaticallyImplyLeading,
        title: _resolveTitle(aurora),
        actions: actions,
        centerTitle: centerTitle,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: forceTransparent ? Colors.transparent : null,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: toolbarHeight,
        titleSpacing: AppSpacing.lg,
        bottom: bottom,
        actionsPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.none,
        ),
      ),
    );
  }

  /// 依据 [aurora] 解析标题 widget：
  /// - [title] 优先（已是 widget，原样透传，颜色由调用方控制）；
  /// - [titleText] 包成 [Text] 并以 aurora 着色（color 优先于主题
  ///   foregroundColor，保证极光品牌色且 light/dark 自动切换）。
  Widget? _resolveTitle(Color? aurora) {
    if (title != null) return title;
    if (titleText == null) return null;
    return Text(titleText!, style: TextStyle(color: aurora));
  }
}
