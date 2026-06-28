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

    // ── 短路：当前已位于目标页，无需 redirect，避免页面闪重建 ──
    if (isLoginRoute && status == AuthStatus.unauthenticated) return null;
    if (isRegisterRoute && status == AuthStatus.unauthenticated) return null;

    if (isSplashRoute) {
      if (status == AuthStatus.unknown) return null;
      if (status == AuthStatus.authenticated) return RoutePaths.conversations;
      return RoutePaths.login;
    }

    if (status == AuthStatus.unknown) return null;

    if (status == AuthStatus.unauthenticated && !isAuthRoute) {
      return RoutePaths.login;
    }

    if (status == AuthStatus.authenticated && (isLoginRoute || isRegisterRoute)) {
      return RoutePaths.conversations;
    }

    return null;
  }
}
