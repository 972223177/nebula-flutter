import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/constants/route_paths.dart';

/// AuthGuard 路由守卫。
///
/// 启动流程由 GoRouter `redirect` + `refreshListenable` 自动驱动：
///   AuthNotifier 自动鉴权 → authStatusProvider 变化
///   → GoRouter 重新评估 redirect → 跳转到目标页。
///
/// ## 防重复跳转
/// 用户已在 auth 页面（login/register）且处于 unauthenticated 态时，
/// [refreshListenable] 的变更仍会触发 GoRouter re-evaluate redirect。
/// 本 guard 对此类 case 统一返回 null，避免 LoginPage → LoginPage 重建。
class AuthGuard {
  static String? redirect(Ref ref, GoRouterState state) {
    final status = ref.watch(authStatusProvider);
    final isAuthRoute = state.matchedLocation.startsWith(RoutePaths.authPrefix);
    final isDebugRoute = state.matchedLocation.startsWith(RoutePaths.debugPrefix) ||
        state.matchedLocation == RoutePaths.ipConfig;
    final isLegalRoute = state.matchedLocation.startsWith(RoutePaths.legalPrefix);

    // 调试工具页面始终放行（无 AuthGuard）
    if (isDebugRoute) return null;
    // 法律文档页（用户协议 / 隐私政策）未登录也可访问
    if (isLegalRoute) return null;

    final target = _computeTarget(status, isAuthRoute);

    // 目标路由等于当前路由时显式置 null，阻止 GoRouter 执行导航造成页面闪重建
    if (target != null && target == state.matchedLocation) return null;
    return target;
  }

  static String? _computeTarget(AuthStatus status, bool isAuth) {
    // ── 鉴权未完成 → 不拦截（初始位置 /conversations 展示 loading 态）──
    if (status == AuthStatus.unknown) return null;

    // ── 用户已在 auth 页面且未认证 → 原地不动 ──
    if (isAuth && status == AuthStatus.unauthenticated) return null;

    // ── 未认证 → 非 auth 页面 → 跳转登录 ──
    if (status == AuthStatus.unauthenticated && !isAuth) {
      return RoutePaths.login;
    }

    // ── 已认证但仍在 auth 页面 → 跳转主页 ──
    if (status == AuthStatus.authenticated && isAuth) {
      return RoutePaths.conversations;
    }

    return null;
  }
}
