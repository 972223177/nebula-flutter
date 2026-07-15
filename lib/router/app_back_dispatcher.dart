import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/exit_double_back_guard.dart';
import '../core/widgets/operation_loading.dart';
import '../core/widgets/top_notification.dart';

/// 系统返回键处理器（根 [RootBackButtonDispatcher]）。
///
/// 只拦截「全局 Loading 遮罩」这一项 Router 标准机制覆盖不到的全局优先级，
/// 其余（GoRoute 出栈、嵌套 branch 路由、Dialog/BottomSheet 关闭、Drawer 关闭、
/// PopScope 阻止退出）全部委托给 [super.didPopRoute] —— 即 go_router 经由
/// [BackButtonDispatcher] 的标准返回链路。
///
/// ## 为什么不再手写 canPop / maybePop / Drawer 回调
///
/// go_router（13+，本项目 17.3.0）接管了系统返回键，其
/// [GoRouterDelegate.popRoute] 通过 `_findCurrentNavigator().maybePop()` 正确回溯
/// 当前激活的 branch navigator，从而原生处理：
///   - 二级 GoRoute 出栈（嵌套 Navigator 中的页面）；
///   - rootNavigator 上的 Dialog / BottomSheet（[ModalRoute]）；
///   - 挂在 branch navigator 上的 Drawer [LocalHistoryEntry]；
///   - 页面的 [PopScope]。
/// 早期手写 `goRouter.canPop() || nav.canPop()` 并集判断与 `nav.maybePop()` 是在
/// 复刻 go_router 已在做的事，且在不同场景（弹窗 / 嵌套 / 根路由）下判断口径不一致，
/// 是历次「补丁」反复出问题的根因。直接信任 [super.didPopRoute] 即可消除这类补丁。
///
/// ## 处理优先级
///
/// 1. Loading 遮罩激活 → 关闭遮罩，消费返回（全局 Overlay，Router 管不到）
/// 2. 其余交由 [super.didPopRoute]（go_router 标准链路）
/// 3. [super] 返回 false（根路由且无可 pop）→ 二次退出守卫（双击退出）
///
/// ## 前提
///
/// - 所有 BottomSheet 必须指定 `useRootNavigator: true`，否则 sheet 推入嵌套
///   Navigator，[maybePop] 看不到 → 退到桌面。
/// - AndroidManifest 必须设置 `android:enableOnBackInvokedCallback="true"`
///   （predictive back，Android 13+/16 强制）。
/// - 不要在原生层重写 `onBackPressed` 拦截返回键：Android 13+ 已弃用该 API，
///   Android 16 强制 predictive back，原生拦截会在下个版本失效。
class LoadingBarrierBackDispatcher extends RootBackButtonDispatcher {
  final ProviderContainer container;

  final ExitDoubleBackGuard _exitGuard = ExitDoubleBackGuard();

  LoadingBarrierBackDispatcher({required this.container});

  @override
  Future<bool> didPopRoute() async {
    // 1. Loading 遮罩（全局 Overlay，Router 标准机制覆盖不到）。
    final op = container.read(operationNotifierProvider);
    if (op.isActive) {
      container.read(operationNotifierProvider.notifier).stop();
      return true;
    }

    // 2. 其余全部交由 go_router 原生返回链路（见类注释）。
    final handled = await super.didPopRoute();
    if (handled) return true;

    // 3. 根路由且无可 pop → 二次退出守卫。
    return _handleRootExit();
  }

  /// 二次退出守卫。
  Future<bool> _handleRootExit() async {
    if (_exitGuard.shouldExit()) {
      await SystemNavigator.pop();
      return true;
    }
    TopNotification.showInfo('再按一次退出应用');
    return true;
  }
}
