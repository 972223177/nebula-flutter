import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 全局 RouteObserver，供子树 Widget 感知自身路由是否处于导航栈顶。
///
/// 用于「被其它路由遮盖时暂停动画」（见 WelcomeView FloatingEmoji，M7）：
/// 当 AI 助手页被 push 路由遮盖时，列表中的 observer 会回调其订阅者的
/// [RouteAware.didPushNext]（暂停），遮盖路由弹出后回调 [RouteAware.didPopNext]
/// （恢复）。
final routeObserverProvider = Provider<RouteObserver<ModalRoute<void>>>(
  (ref) => RouteObserver<ModalRoute<void>>(),
);
