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
///
/// ## 防重复跳转
/// 用户已在 auth 页面（login/register）且处于 unauthenticated 态时，
/// [refreshListenable] 的变更仍会触发 GoRouter re-evaluate redirect。
/// 本 guard 对此类 case 统一返回 null，避免 LoginPage → LoginPage 重建。
class AuthGuard {
  static String? redirect(Ref ref, GoRouterState state) {
    final status = ref.watch(authStatusProvider);
    final isSplashRoute = state.matchedLocation == RoutePaths.splash;
    final isAuthRoute = state.matchedLocation.startsWith(RoutePaths.authPrefix);
    final isDebugRoute = state.matchedLocation.startsWith(RoutePaths.debugPrefix) ||
        state.matchedLocation == RoutePaths.ipConfig;

    // 调试工具页面始终放行（无 AuthGuard）
    if (isDebugRoute) return null;

    final target = _computeTarget(status, isSplashRoute, isAuthRoute);

    // 目标路由等于当前路由时显式置 null，阻止 GoRouter 执行导航造成页面闪重建
    if (target != null && target == state.matchedLocation) return null;
    return target;
  }

  static String? _computeTarget(
      AuthStatus status, bool isSplash, bool isAuth) {
    // ── 用户已在 auth 页面且未认证 → 原地不动 ──
    // 包含 /auth/login 和 /auth/register，防止 refreshListenable
    // 触发重复 redirect 导致页面闪重建。
    if (isAuth && status == AuthStatus.unauthenticated) return null;

    if (isSplash) {
      if (status == AuthStatus.unknown) return null;
      if (status == AuthStatus.authenticated) return RoutePaths.conversations;
      return RoutePaths.login;
    }

    // 鉴权未完成（splash 之外不应出现，但兜底）
    if (status == AuthStatus.unknown) return null;

    // 未认证 → 非 auth 页面 → 跳转登录
    if (status == AuthStatus.unauthenticated && !isAuth) {
      return RoutePaths.login;
    }

    // 已认证但仍在 auth 页面 → 跳转主页
    if (status == AuthStatus.authenticated && isAuth) {
      return RoutePaths.conversations;
    }

    return null;
  }
}
