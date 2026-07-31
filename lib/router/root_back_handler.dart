import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/utils/exit_double_back_guard.dart';
import 'package:nebula_flutter/core/widgets/operation_loading.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';

/// 根路由系统返回的统一处理：loading 遮罩关闭 / 二次返回才退出。
///
/// 被两处复用，确保「拦截系统返回、二次确认退出」逻辑单一可信：
/// - [LoadingBarrierBackDispatcher.invokeCallback]：旧 Android / 非 predictive
///   back 经由 `didPopRoute` 触发；
/// - HomePage 的 [PopScope.onPopInvokedWithResult]：Android 13+ 开启 predictive
///   back 后，根路由若无 [PopScope] 框架就不会接管返回（直接 finish Activity），
///   故由 [PopScope] 声明接管、在本回调中执行同样的守卫逻辑。
///
/// 守卫实例取自 [exitDoubleBackGuardProvider]，与 dispatcher 共用同一计时窗口。
///
/// 返回 true 表示本次返回已被消费（关闭 loading / 已提示 / 已退出）。
Future<bool> handleRootBack(ProviderContainer container) async {
  final op = container.read(operationNotifierProvider);
  if (op.isActive) {
    container.read(operationNotifierProvider.notifier).stop();
    return true;
  }
  if (container.read(exitDoubleBackGuardProvider).shouldExit()) {
    await SystemNavigator.pop();
    return true;
  }
  TopNotification.showInfo('再按一次退出应用');
  return true;
}

/// 强制 Flutter 接管所有系统返回（predictive back）。
///
/// 作为 [WidgetsApp.onNavigationNotification] 回调使用：恒置
/// [SystemNavigator.setFrameworkHandlesBack] 为 `true`，覆盖 GoRouter 嵌套
/// Navigator 在 Android 13+ 下把根 shell 路由（isFirst + bubble）误报为
/// `canHandlePop: false`、从而与抽屉/子页/弹窗的 `true` 在
/// `RouteNotificationMessages` 聚合时被覆盖、导致系统直接 finish Activity 的问题。
///
/// 本项目所有返回本就应由 Flutter 接管（抽屉/弹窗先关，根路由交 [PopScope] /
/// [LoadingBarrierBackDispatcher] 做二次退出，真正退出走显式
/// [SystemNavigator.pop]），故恒置 true 始终成立。返回 true 截断冒泡，避免后续
/// 通知把值改回 false。
/// 返回链路统一埋点 tag。
// const _backLog = NebulaLogger('SystemBack');

bool forceFrameworkHandlesBack(NavigationNotification notification) {
  // _backLog.info(
  //   'onNavigationNotification canHandlePop=${notification.canHandlePop}'
  //   ' → setFrameworkHandlesBack(true)',
  // );
  SystemNavigator.setFrameworkHandlesBack(true);
  return true;
}
