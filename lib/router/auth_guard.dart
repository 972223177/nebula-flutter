import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../core/constants/auth_status.dart';
import '../core/constants/route_paths.dart';

/// AuthGuard 路由守卫。
///
/// 启动流程由 GoRouter `redirect` + `refreshListenable` 自动驱动：
///   AuthNotifier.build() 自动开始鉴权 → AuthInitial（unknown）
///   → GoRouter 停留在 /splash → 鉴权完成→refreshListenable通知
///   → redirect 重新评估 → 跳转到目标页
class AuthGuard {
  static String? redirect(Ref ref, GoRouterState state) {
    final status = ref.watch(authStatusProvider);
    final isSplashRoute = state.matchedLocation == RoutePaths.splash;
    final isAuthRoute = state.matchedLocation.startsWith(RoutePaths.authPrefix);
    final isLoginRoute = state.matchedLocation == RoutePaths.login;
    final isRegisterRoute = state.matchedLocation == RoutePaths.register;

    final target = _computeTarget(status, isSplashRoute, isAuthRoute, isLoginRoute, isRegisterRoute);

    // 目标路由==当前路由：GoRouter 仍会执行导航造成页面闪重建，显式置 null 阻止
    if (target != null && target == state.matchedLocation) return null;
    return target;
  }

  static String? _computeTarget(
      AuthStatus status, bool isSplash, bool isAuth, bool isLogin, bool isRegister) {
    // ── 已在目标页，无需 redirect ──
    if (isLogin && status == AuthStatus.unauthenticated) return null;
    if (isRegister && status == AuthStatus.unauthenticated) return null;

    if (isSplash) {
      if (status == AuthStatus.unknown) return null;
      if (status == AuthStatus.authenticated) return RoutePaths.conversations;
      return RoutePaths.login;
    }

    if (status == AuthStatus.unknown) return null;

    if (status == AuthStatus.unauthenticated && !isAuth) {
      return RoutePaths.login;
    }

    if (status == AuthStatus.authenticated && (isLogin || isRegister)) {
      return RoutePaths.conversations;
    }

    return null;
  }
}
