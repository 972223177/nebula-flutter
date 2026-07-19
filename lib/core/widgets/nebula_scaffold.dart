import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

/// 沉浸式 Scaffold — 暗色极光主场的 Scaffold 封装。
///
/// **设计意图**（plan PR1C，v1.2-后修正）：
/// - 暗色下 [Scaffold] 透明让 [NebulaBackground]（极光渐变底）贯通 body 区，
///   避免 M3 stock 默认 scaffoldBackgroundColor（`scheme.surface`）把极光底
///   截断在 body 边界；
/// - `extendBodyBehindAppBar` / `extendBody` 默认 **false**：body 区严格限制在
///   AppBar 与 BottomNav 之间，AppBar/BottomNav 自身背景色覆盖 body 区域，
///   避免 body 颜色"侵入"它们的视觉边界；
/// - AppBar hairline 1px 极光下边线保留（仅 dark + 非桌面端），形成可滚动
///   body 与 AppBar 之间的清晰分隔；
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
///
/// **滚动渐入（plan 极光主题 1c）**：内部包
/// `NotificationListener<ScrollNotification>` 追踪 body 纵向滚动 offset，
/// 注入给 [_AppBarWithHairline] 控制 hairline 透明度（顶部 0，滚动 8dp 内
/// 渐入 1）。**不**拦截事件（`onNotification` 返回 `false`），让 notification
/// 继续冒泡给可能存在的祖先 listener，避免破坏现有滚动链路。
class NebulaScaffold extends StatefulWidget {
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

  /// **opt-in** —— 抽屉开合时联动系统返回手势接管标志（Android 13+ predictive
  /// back 抽屉返回修复，参考 `docs/dev-environment.md` §3 / 记忆 69724329）。
  ///
  /// 默认 `false`：**不改变任何既有行为**（NebulaScaffold 仍是 Scaffold 透明封装，
  /// 不接管返回 / 路由）。调用方按页开启（`syncFrameworkBackOnDrawer: true`）。
  ///
  /// 开启时，本组件在内部把 [onDrawerChanged] 包一层：
  /// 1. **先**调用用户传入的 `onDrawerChanged?`（既有的本地状态同步逻辑不受影响）；
  /// 2. **再**执行框架级 sync：
  ///    - 打开 → `SystemNavigator.setFrameworkHandlesBack(true)`（让框架接管返回，
  ///      使系统返回手势优先关闭抽屉而非直接 `finish Activity`）；
  ///    - 关闭 → `SystemNavigator.setFrameworkHandlesBack(Navigator.of(context).canPop())`
  ///      （恢复为框架按当前 Navigator 栈的默认接管判断）。
  ///
  /// **真实设备 / 模拟器验证要求（必读）**：本参数**仅**修正 `setFrameworkHandlesBack`
  /// 标志，属框架级行为。GoRouter `StatefulShellRoute` 嵌套 Navigator 可能使根
  /// `maybePop` 不下钻子 Navigator 的抽屉 `LocalHistoryEntry`，导致根返回仍直接 finish
  /// Activity（见 13-CONTEXT.md D-13-02 / 记忆 69724329）。因此开启后**必须**真机 /
  /// 模拟器验证抽屉返回是否确实由框架接管；单测只能验证「sync 接线是否接对」（false
  /// confidence），不能作为完成判据。
  final bool syncFrameworkBackOnDrawer;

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
    this.syncFrameworkBackOnDrawer = false,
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
    this.extendBodyBehindAppBar = false,
    this.extendBody = false,
    this.restorationId,
  });

  @override
  State<NebulaScaffold> createState() => _NebulaScaffoldState();
}

class _NebulaScaffoldState extends State<NebulaScaffold> {
  /// body 纵向滚动 offset（dp）。由 [NotificationListener] 写入，
  /// 供 [_AppBarWithHairline] 驱动 hairline 透明度。
  ///
  /// **生命周期**：State dispose 时同步释放（[dispose]），避免 ValueNotifier
  /// 持有的 listener 列表在 widget tree 卸载后仍被引用。
  final ValueNotifier<double> _scrollOffset = ValueNotifier(0);

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  /// 滚动通知回调：仅追踪纵向 offset，**不**拦截事件
  /// （返回 `false` 让 notification 继续冒泡给祖先 listener，避免破坏现有
  /// 滚动链路，例如 [RefreshIndicator] / [EasyRefresh] / 自定义跟踪器）。
  ///
  /// 横向滚动（`metrics.axis == Axis.horizontal`，如 tag 栏）不写入 offset，
  /// 防止 AppBar hairline 误触发。
  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical) {
      _scrollOffset.value = notification.metrics.pixels.clamp(
        0.0,
        double.infinity,
      );
    }
    return false;
  }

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
    // 不暴露 AppBar.copyWith），通过 Stack 叠在原 AppBar 底部之上，
    // preferredSize 保持与原 AppBar 一致（不加 1）——避免 Column 布局与
    // AppBar 内部 kToolbarHeight / statusBar 不一致导致 overflow 8px。
    PreferredSizeWidget? effectiveAppBar = widget.appBar;
    if (isDark && !isDesktop && widget.appBar != null) {
      effectiveAppBar = _AppBarWithHairline(
        widget.appBar!,
        scrollOffset: _scrollOffset,
      );
    }

    // body 滚动追踪：仅追踪纵向，**不**拦截事件。
    // body 为 null（无 body，如仅 showBottomSheet / dialog）时跳过监听器。
    final body = widget.body;
    final effectiveBody = body == null
        ? null
        : NotificationListener<ScrollNotification>(
            onNotification: _handleScrollNotification,
            child: body,
          );

    // 抽屉开合回调：默认透传用户回调（保持「不接管返回」纯净原则，行为不变）。
    // 仅当 [syncFrameworkBackOnDrawer] 开启时，包一层框架级 sync：
    // 先调用户回调（既有本地状态同步不受影响），再按开合状态联动
    // `SystemNavigator.setFrameworkHandlesBack`（参考 D-13-02 / 记忆 69724329）。
    final userOnDrawerChanged = widget.onDrawerChanged;
    final DrawerCallback? effectiveOnDrawerChanged;
    if (!widget.syncFrameworkBackOnDrawer) {
      effectiveOnDrawerChanged = userOnDrawerChanged;
    } else {
      effectiveOnDrawerChanged = (bool open) {
        // 1) 先调用户回调（本地状态同步等既有权限逻辑不受影响）。
        userOnDrawerChanged?.call(open);
        // 2) 再执行框架级 sync：打开→恒接管；关闭→恢复为 Navigator.canPop()。
        if (open) {
          SystemNavigator.setFrameworkHandlesBack(true);
        } else {
          SystemNavigator.setFrameworkHandlesBack(Navigator.of(context).canPop());
        }
      };
    }

    return Scaffold(
      key: widget.scaffoldKey,
      appBar: effectiveAppBar,
      body: effectiveBody,
      floatingActionButton: widget.floatingActionButton,
      floatingActionButtonLocation: widget.floatingActionButtonLocation,
      floatingActionButtonAnimator: widget.floatingActionButtonAnimator,
      persistentFooterButtons: widget.persistentFooterButtons,
      persistentFooterAlignment: widget.persistentFooterAlignment,
      persistentFooterDecoration: widget.persistentFooterDecoration,
      drawer: widget.drawer,
      onDrawerChanged: effectiveOnDrawerChanged,
      endDrawer: widget.endDrawer,
      onEndDrawerChanged: widget.onEndDrawerChanged,
      drawerDragStartBehavior: widget.drawerDragStartBehavior,
      drawerBarrierDismissible: widget.drawerBarrierDismissible,
      bottomNavigationBar: widget.bottomNavigationBar,
      bottomSheet: widget.bottomSheet,
      bottomSheetScrimBuilder: widget.bottomSheetScrimBuilder,
      backgroundColor: widget.backgroundColor,
      resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
      primary: widget.primary,
      drawerEdgeDragWidth: widget.drawerEdgeDragWidth,
      drawerEnableOpenDragGesture: widget.drawerEnableOpenDragGesture,
      endDrawerEnableOpenDragGesture: widget.endDrawerEnableOpenDragGesture,
      drawerScrimColor: widget.drawerScrimColor,
      extendBody: isDark && !isDesktop && widget.extendBody,
      extendBodyBehindAppBar:
          isDark && !isDesktop && widget.extendBodyBehindAppBar,
      restorationId: widget.restorationId,
    );
  }
}

/// Scaffold 私有 `_defaultBottomSheetScrimBuilder` 的占位实现（不在此
/// 重新实现 Material stock 逻辑——直接复用 Scaffold 内部默认值会更难）。
Widget? _defaultBottomSheetScrimBuilder(
  BuildContext context,
  Animation<double> animation,
) => null;

/// AppBar + 1px 弱化下边线 的 [PreferredSizeWidget] 包装。
///
/// **不接管任何返回 / 路由行为**：仅作为视觉装饰 wrapper，不拦截 hitTest、
/// 不挂 Navigator observer，与 7dbdf7f / 31c4099 / 871af10 / 3af0715
/// 已建立的返回链路完全解耦。
///
/// **实现要点**：用 [Stack] 把 1px hairline 叠在原 AppBar 底部之上，
/// preferredSize 保持与原 AppBar 一致（不加 1）——避免 Column 布局与
/// AppBar 内部 kToolbarHeight / statusBar 不一致导致 overflow 8px。
///
/// **颜色策略（plan 极光主题 1c）**：hairline 颜色走
/// `colorScheme.outlineVariant.withValues(alpha: 0.3)`，而非极光渐变。原因是
/// AppBar 透明 + `extendBodyBehindAppBar=true` 时，可滚动 body 的内容会从
/// AppBar 下方穿过，极光 hairline 在最上层会"浮"在内容之上，与列表 separator
/// 形成"满屏极光分割线"的视觉割裂。退化为 `outlineVariant` 弱化色后：
/// - hairline 仅作"低调背景边界"，让极光品牌骨架落在内容区（list separator）
///   而非每条边线；
/// - 内容滚到 AppBar 下方时，hairline 视觉权重足够低，不会与列表 separator
///   形成冲突。
///
/// **滚动渐入（plan 极光主题 1c）**：当 [scrollOffset] 传入时，hairline
/// opacity 跟随 offset 渐入：offset ≤ 0 → opacity 0（顶部沉浸式，不显示
/// hairline 避免与列表 separator 视觉冲突），offset ≥ 8dp → opacity 1。
/// [ValueListenableBuilder] 只重建 hairline 子树，AppBar 主体零重建成本。
class _AppBarWithHairline extends StatelessWidget
    implements PreferredSizeWidget {
  final PreferredSizeWidget appBar;

  /// 滚动 offset 监听源（来自 [_NebulaScaffoldState._scrollOffset]）。
  /// 为 null 时 hairline 始终 opacity 1（兼容桌面端 / 测试场景）。
  final ValueListenable<double>? scrollOffset;

  /// 渐入阈值（dp）。body 滚动 offset 达到此值时 hairline 完全显示。
  /// 8dp = M3 standard 滚动状态切换的视觉阈值。
  static const double _revealThreshold = 8;

  const _AppBarWithHairline(this.appBar, {this.scrollOffset});

  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) {
    final hairlineColor = Theme.of(context)
        .colorScheme
        .outlineVariant
        .withValues(alpha: 0.3);
    // 1px 弱化色 hairline 内部 widget（不裹 Positioned，因 [Positioned] 是
    // [ParentDataWidget] 须直接作 [Stack] 的 child，由下面两个分支各自包 Positioned）。
    final hairline = SizedBox(
      height: 1,
      child: ColoredBox(color: hairlineColor),
    );

    final Widget resolvedHairline;
    if (scrollOffset == null) {
      // 桌面端 / 无 body 场景：hairline 始终 opacity 1，无渐入。
      // 仍包 [IgnorePointer]（默认 `ignoring: true`）让 hitTest 穿透到 AppBar。
      resolvedHairline = Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: IgnorePointer(child: hairline),
      );
    } else {
      // 移动端 + 暗色：hairline opacity 跟随 body 纵向滚动 offset 渐入。
      // 0 → 0，threshold → 1，中间线性插值。AlwaysScrollableScrollPhysics
      // + 空列表场景下 offset 恒为 0，此时 t=0 → Opacity 0 → hairline 完全
      // 透明（顶部沉浸式）。无论 opacity 如何，hairline 1px 始终
      // `IgnorePointer(ignoring: true)`，让 hitTest 穿透到下层 AppBar，
      // 避免 1px hairline 拦截 AppBar 底部按钮（如返回 / 菜单）的点击。
      resolvedHairline = ValueListenableBuilder<double>(
        valueListenable: scrollOffset!,
        builder: (context, offset, _) {
          final t = (offset / _revealThreshold).clamp(0.0, 1.0);
          return Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Opacity(opacity: t, child: hairline),
            ),
          );
        },
      );
    }

    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [appBar, resolvedHairline],
    );
  }
}
