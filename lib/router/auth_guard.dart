import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../core/constants/auth_status.dart';

/// AuthGuard 路由守卫。
/// redirect 逻辑：
/// 1. 在 /splash 不拦截
/// 2. 未登录且不在 auth 页 → /auth/login
/// 3. 已登录且在 auth 页 → /conversations（StatefulShellRoute 第一个 branch）
/// 4. 其他放行
class AuthGuard {
  static String? redirect(Ref ref, GoRouterState state) {
    final status = ref.watch(authStatusProvider);
    final isAuthRoute = state.matchedLocation.startsWith('/auth');
    final isSplashRoute = state.matchedLocation == '/splash';
    final isLoginRoute = state.matchedLocation == '/auth/login';

    // Splash 页不拦截
    if (isSplashRoute) return null;

    // 状态未知时不拦截（等待 Splash 页完成初始化）
    if (status == AuthStatus.unknown) return null;

    if (status == AuthStatus.unauthenticated && !isAuthRoute) {
      return '/auth/login';
    }

    if (status == AuthStatus.authenticated &&
        (isLoginRoute || state.matchedLocation == '/auth/register')) {
      return '/conversations';
    }

    return null;
  }
}
