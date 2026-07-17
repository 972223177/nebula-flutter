import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 沉浸式 Scaffold — 暗色极光主场的 Scaffold 透明封装。
///
/// **设计意图**（plan PR1C）：
/// - 暗色下 [Scaffold] 透明让 [NebulaBackground]（极光渐变底）贯通整个
///   页面，避免 M3 stock 默认 scaffoldBackgroundColor（`scheme.surface`）
///   把极光底"截断"在 AppBar / BottomNav 两侧；
/// - `extendBodyBehindAppBar` + `extendBody` 让 body 内容延伸到 AppBar /
///   BottomNav 下方，AppBar / BottomNav 透明后视觉上"浮在内容之上"；
/// - 仅 dark mode + 非桌面端启用；light 模式保持 stock，桌面端关闭
///   BackdropFilter 路径避免大窗口合成层开销。
///
/// **透明封装原则**（plan §关键设计约束 #15 — **不接管任何返回 / 路由行为**）：
/// - 透传 `Scaffold` 全部参数；
/// - **不**挂 Navigator observer / RouteAware / PopScope / Dialog 拦截；
/// - **不**改写 `canPop` / `onPopInvoked` / `nav.maybePop` / `closeDrawer` 等
///   返回链路副作用；
/// - 返回链路由调用方在外层维护（参考 commit 7dbdf7f PopScope +
///   31c4099 Builder pattern + 871af10 invokeCallback +
///   3af0715 super.didPopRoute 透传）；
/// - AppBar 的 hairline 注入仅在 dark + 非桌面端生效（视觉装饰，
///   非交互，无 hitTest 拦截）。
///
/// **桌面端分支**：`Platform.isMacOS || isWindows || isLinux` 时：
/// - 不注入 AppBar.bottom hairline（避免不必要的合成层）；
/// - 不强制 extendBody（避免大窗口下 body 内容溢出视觉区）；
/// - Scaffold 走 stock 视觉。
class NebulaScaffold extends StatelessWidget {
  /// AppBar（暗色下自动追加 1px 极光下边线）。
  final PreferredSizeWidget? appBar;

  /// 主内容。
  final Widget? body;

  /// 悬浮按钮。
  final Widget? floatingActionButton;

  /// 悬浮按钮位置。
  final FloatingActionButtonLocation? floatingActionButtonLocation;

  /// 悬浮按钮动画。
  final FloatingActionButtonAnimator? floatingActionButtonAnimator;

  /// 持久底部按钮。
  final List<Widget>? persistentFooterButtons;

  /// 持久底部按钮对齐。
  final AlignmentDirectional persistentFooterAlignment;

  /// 持久底部按钮装饰。
  final BoxDecoration? persistentFooterDecoration;

  /// 持久底部 sheet。
  final Widget? bottomSheet;

  /// bottomSheet 遮罩构建器。
  final Widget? Function(BuildContext, Animation<double>)
  bottomSheetScrimBuilder;

  /// 持久底部 NavigationBar。
  final Widget? bottomNavigationBar;

  /// 左侧抽屉（保留 `d8d9f8a` Scaffold.drawer 承载方式）。
  final Widget? drawer;

  /// 抽屉打开状态回调。
  final DrawerCallback? onDrawerChanged;

  /// 右侧抽屉。
  final Widget? endDrawer;

  /// 右侧抽屉打开状态回调。
  final DrawerCallback? onEndDrawerChanged;

  /// 抽屉拖拽起始行为。
  final DragStartBehavior drawerDragStartBehavior;

  /// 抽屉遮罩可关闭。
  final bool drawerBarrierDismissible;

  /// 抽屉边缘拖拽宽度。
  final double? drawerEdgeDragWidth;

  /// 抽屉启用状态。
  final bool drawerEnableOpenDragGesture;

  /// 右侧抽屉拖拽启用。
  final bool endDrawerEnableOpenDragGesture;

  /// 抽屉遮罩色。
  final Color? drawerScrimColor;

  /// Scaffold key（透传 `d8d9f8a` 的 `_scaffoldKey`）。
  final Key? scaffoldKey;

  /// Scaffold 背景色（dark 下默认 null，依赖 NebulaBackground）。
  final Color? backgroundColor;

  /// resizeToAvoidBottomInset。
  final bool? resizeToAvoidBottomInset;

  /// primary 是否为 true。
  final bool primary;

  /// 扩展 body 到 AppBar 下方（dark only）。
  final bool extendBodyBehindAppBar;

  /// 扩展 body 到 BottomNav 下方（dark only）。
  final bool extendBody;

  /// restorationId。
  final String? restorationId;

  const NebulaScaffold({
    super.key,
    this.appBar,
    this.body,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.floatingActionButtonAnimator,
    this.persistentFooterButtons,
    this.persistentFooterAlignment = AlignmentDirectional.centerEnd,
    this.persistentFooterDecoration,
    this.bottomSheet,
    this.bottomSheetScrimBuilder = _defaultBottomSheetScrimBuilder,
    this.bottomNavigationBar,
    this.drawer,
    this.onDrawerChanged,
    this.endDrawer,
    this.onEndDrawerChanged,
    this.drawerDragStartBehavior = DragStartBehavior.start,
    this.drawerBarrierDismissible = true,
    this.drawerEdgeDragWidth,
    this.drawerEnableOpenDragGesture = true,
    this.endDrawerEnableOpenDragGesture = true,
    this.drawerScrimColor,
    this.scaffoldKey,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
    this.primary = true,
    this.extendBodyBehindAppBar = true,
    this.extendBody = true,
    this.restorationId,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;

    // 暗色 + 非桌面端：自动给 AppBar 注入 1px 极光下边线（视觉装饰，
    // 不接管任何返回 / 路由行为）。
    // 用 [PreferredSizeWidget] wrapper 而非 AppBar.copyWith（Flutter SDK
    // 不暴露 AppBar.copyWith），通过 Column + 原 AppBar + 1px hairline
    // 实现，整体 preferredSize = 原 AppBar + 1。
    PreferredSizeWidget? effectiveAppBar = appBar;
    if (isDark && !isDesktop && appBar != null) {
      effectiveAppBar = _AppBarWithHairline(appBar!);
    }

    return Scaffold(
      key: scaffoldKey,
      appBar: effectiveAppBar,
      body: body,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      floatingActionButtonAnimator: floatingActionButtonAnimator,
      persistentFooterButtons: persistentFooterButtons,
      persistentFooterAlignment: persistentFooterAlignment,
      persistentFooterDecoration: persistentFooterDecoration,
      drawer: drawer,
      onDrawerChanged: onDrawerChanged,
      endDrawer: endDrawer,
      onEndDrawerChanged: onEndDrawerChanged,
      drawerDragStartBehavior: drawerDragStartBehavior,
      drawerBarrierDismissible: drawerBarrierDismissible,
      bottomNavigationBar: bottomNavigationBar,
      bottomSheet: bottomSheet,
      bottomSheetScrimBuilder: bottomSheetScrimBuilder,
      backgroundColor: backgroundColor,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      primary: primary,
      drawerEdgeDragWidth: drawerEdgeDragWidth,
      drawerEnableOpenDragGesture: drawerEnableOpenDragGesture,
      endDrawerEnableOpenDragGesture: endDrawerEnableOpenDragGesture,
      drawerScrimColor: drawerScrimColor,
      extendBody: isDark && !isDesktop && extendBody,
      extendBodyBehindAppBar: isDark && !isDesktop && extendBodyBehindAppBar,
      restorationId: restorationId,
    );
  }
}

/// Scaffold 私有 `_defaultBottomSheetScrimBuilder` 的占位实现（不在此
/// 重新实现 Material stock 逻辑——直接复用 Scaffold 内部默认值会更难）。
Widget? _defaultBottomSheetScrimBuilder(
  BuildContext context,
  Animation<double> animation,
) => null;

/// AppBar + 1px 极光下边线 的 [PreferredSizeWidget] 包装。
///
/// **不接管任何返回 / 路由行为**：仅作为视觉装饰 wrapper，不拦截 hitTest、
/// 不挂 Navigator observer，与 7dbdf7f / 31c4099 / 871af10 / 3af0715
/// 已建立的返回链路完全解耦。
///
/// **实现要点**：用 [Stack] 把 1px hairline 叠在原 AppBar 底部之上，
/// preferredSize 保持与原 AppBar 一致（不加 1）——避免 Column 布局与
/// AppBar 内部 kToolbarHeight / statusBar 不一致导致 overflow 8px。
class _AppBarWithHairline extends StatelessWidget
    implements PreferredSizeWidget {
  final PreferredSizeWidget appBar;

  const _AppBarWithHairline(this.appBar);

  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        appBar,
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SizedBox(
            height: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: AppColors.auroraGradient),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
