import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/exit_double_back_guard.dart';
import '../core/widgets/operation_loading.dart';
import '../core/widgets/top_notification.dart';
import 'app_router.dart';

/// 系统返回键处理器（根 [BackButtonDispatcher]）。
///
/// 是 Android 系统返回键的**唯一可靠切入点**：页面级 [PopScope] 在
/// [StatefulShellRoute] 等嵌套 Navigator 场景下收不到系统返回。故「遮罩关闭」与
/// 「二次返回退出」都集中在此处理，避免与页面级逻辑重复/失效。
///
/// 处理优先级：
/// 1. loading 遮罩激活 → 先关闭遮罩，消费返回（不退出）；
/// 2. 处于子路由（[GoRouter.canPop] 为真）→ 返回 false，交给 GoRouter 正常返回；
/// 3. 已在根路由（Home/Login）→ 首次提示「再按一次退出应用」，窗口期内再次返回才
///    真正退出（[SystemNavigator.pop]）。
class LoadingBarrierBackDispatcher extends RootBackButtonDispatcher {
  final WidgetRef _ref;
  final ExitDoubleBackGuard _exitGuard = ExitDoubleBackGuard();
  LoadingBarrierBackDispatcher(this._ref);

  /// 注册根返回回调。在 [MaterialApp.router] 构建前调用一次即可。
  void install() {
    addCallback(_handlePop);
  }

  Future<bool> _handlePop() async {
    final op = _ref.read(operationNotifierProvider);
    if (op.isActive) {
      _ref.read(operationNotifierProvider.notifier).stop();
      return true;
    }
    // 子路由内：交给 GoRouter 正常返回（不触发退出提示）。
    if (_ref.read(goRouterProvider).canPop()) return false;
    // 根路由：二次返回才退出。
    if (_exitGuard.shouldExit()) {
      await SystemNavigator.pop();
      return true;
    }
    TopNotification.showInfo('再按一次退出应用');
    return true;
  }
}
