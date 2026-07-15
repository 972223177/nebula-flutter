import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/exit_double_back_guard.dart';
import '../core/widgets/operation_loading.dart';
import '../core/widgets/top_notification.dart';
import 'app_router.dart';

/// 系统返回键处理器（根 [RootBackButtonDispatcher]）。
///
/// 是 Android 系统返回键的**唯一可靠切入点**：页面级 [PopScope] 在
/// [StatefulShellRoute] 等嵌套 Navigator 场景下收不到系统返回。故「遮罩关闭」与
/// 「二次返回退出」都集中在此处理，避免与页面级逻辑重复/失效。
///
/// 处理优先级：
/// 1. loading 遮罩激活 → 先关闭遮罩，消费返回（不退出）；
/// 2. GoRouter 路由栈**或** root Navigator 栈任一可 pop →
///    交给 Flutter 标准 pop 流程（[Navigator.maybePop] 按栈顺序关闭
///    ModalRoute / GoRoute，不触发退出提示）；
/// 3. 已在根路由（Home/Login）→ 首次提示「再按一次退出应用」，窗口期内再次返回才
///    真正退出（[SystemNavigator.pop]）。
///
/// **为何取并集**（2026-07 二次修订）：GoRouter 17.x 用嵌套 Navigator
/// 架构，单一 API 无法覆盖：
/// - `GoRouter.canPop()` 感知嵌套 GoRoute（Push 子路由后栈深度 > 1），
///   **也**感知 rootNavigator 上的 ModalRoute（canPop 实现第一步就检查
///   rootNavigator.canPop()）。但**不感知** push 到嵌套 Navigator 但
///   不在 ShellRoute 下的 BottomSheet（详见 docs/dialog-dismiss-policy.md）。
/// - `rootNavigator.canPop()` 感知 ModalRoute，**不感知**嵌套 GoRoute
///   （rootNavigator 上只有一个占位 Route）。
///
/// `router.canPop() || rootNavigator.canPop()` 任一为 true 就让 Flutter
/// 标准 pop 流程处理（[Navigator.maybePop] 按栈顺序依次关闭
/// ModalRoute / GoRoute，无需 dispatcher 额外分类）。
///
/// **重要前提**：所有 BottomSheet 必须显式 `useRootNavigator: true`，
/// 否则 sheet 推到嵌套 Navigator，GoRouter.canPop 和 rootNavigator.canPop
/// 都看不到 → Android 16 上退到桌面（详见 docs/dialog-dismiss-policy.md）。
///
/// **AndroidManifest 配套**：必须设置
/// `android:enableOnBackInvokedCallback="true"`，
/// 否则 Flutter OnBackInvokedCallback 链路不生效，Android 系统直接
/// finish Activity（详见 commit 同名 commit message）。
class LoadingBarrierBackDispatcher extends RootBackButtonDispatcher {
  /// 全局 Riverpod 容器（生产环境是顶层 [ProviderContainer]，测试环境
  /// 由 `ProviderContainer(overrides: ...)` 提供）。
  final ProviderContainer container;

  /// rootNavigator 的 key（从 [globalNavigatorKeyProvider] 读取，与
  /// [GoRouter] 的 navigatorKey 共用同一个实例）。
  GlobalKey<NavigatorState> get _rootNavigatorKey =>
      container.read(globalNavigatorKeyProvider);

  final ExitDoubleBackGuard _exitGuard = ExitDoubleBackGuard();

  LoadingBarrierBackDispatcher({required this.container});

  /// 注册根返回回调。在 [MaterialApp.router] 构建前调用一次即可。
  void install() {
    addCallback(handleBackPress);
  }

  /// 系统返回键处理入口。[RootBackButtonDispatcher] 回调 + `@visibleForTesting`
  /// 暴露给测试调用，断言不同场景下的消费/不消费语义。
  @visibleForTesting
  Future<bool> handleBackPress() async {
    // 1. loading 遮罩激活 → 关闭遮罩并消费返回（不退出）。
    final op = container.read(operationNotifierProvider);
    if (op.isActive) {
      container.read(operationNotifierProvider.notifier).stop();
      return true;
    }

    // 2. ★ 关键修复（2026-07 二次修订）：取并集覆盖所有场景。
    //
    //    GoRouter 17.x 用嵌套 Navigator 架构，二级页面的 GoRoute 推入
    //    嵌套 Navigator，rootNavigator 上只有一个占位 Route。单一 API
    //    都不够：
    //
    //    - goRouter.canPop()：感知嵌套 GoRoute ✓，rootNavigator ModalRoute ✓
    //      (GoRouter 17.3.0 canPop 实现第一步就检查 navigatorKey.currentState)
    //    - rootNavigator.canPop()：感知 rootNavigator ModalRoute ✓，
    //      嵌套 GoRoute ✗（rootNavigator 上看不到）
    //
    //    只用任一 API 都会在某种场景下误判。Android 16 实测：
    //    - 弹窗打开（根路由 + Dialog）：原 dispatcher 用 goRouter.canPop
    //      时返回 false → 走退出分支 → 弹窗不响应
    //    - 二级页面（嵌套 GoRoute，无弹窗）：只看 rootNavigator 时
    //      返回 false → 走退出分支 → Android 16 直接退到桌面
    //
    //    取并集任一为 true → return false → Flutter 标准 pop 流程
    //    (Navigator.maybePop) 按栈顺序自动关闭 ModalRoute / GoRoute，
    //    无需 dispatcher 额外分类。
    final router = container.read(goRouterProvider);
    final nav = _rootNavigatorKey.currentState;
    if (router.canPop() || (nav != null && nav.canPop())) {
      return false;
    }

    // 3. 根路由（GoRoute 栈仅根 + rootNavigator 仅占位 Route）→ 二次返回才退出。
    if (_exitGuard.shouldExit()) {
      await SystemNavigator.pop();
      return true;
    }
    TopNotification.showInfo('再按一次退出应用');
    return true;
  }
}
