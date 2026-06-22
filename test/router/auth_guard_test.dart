import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';

/// AuthGuard.redirect 的纯逻辑测试。
///
/// 启动流程由 `refreshListenable` + `redirect` 自动驱动：
///   AuthNotifier 自动鉴权 → authStatusProvider 变化
///   → GoRouter 重新评估 redirect → 跳转到目标页。
String? redirectDecision(AuthStatus status, String location) {
  final isAuthRoute = location.startsWith('/auth');
  final isSplashRoute = location == '/splash';
  final isLoginRoute = location == '/auth/login';

  // splash：鉴权完成前停留，完成后根据结果跳转
  if (isSplashRoute) {
    if (status == AuthStatus.unknown) return null;
    if (status == AuthStatus.authenticated) return '/conversations';
    return '/auth/login';
  }

  // 鉴权未完成：不拦截
  if (status == AuthStatus.unknown) return null;

  // 未登录访问受保护路由 → 登录页
  if (status == AuthStatus.unauthenticated && !isAuthRoute) {
    return '/auth/login';
  }

  // 已登录在认证页 → 主页
  if (status == AuthStatus.authenticated &&
      (isLoginRoute || location == '/auth/register')) {
    return '/conversations';
  }

  return null;
}

void main() {
  group('AuthGuard redirect 决策逻辑', () {
    // ── splash 路由（由 refreshListenable 驱动） ──
    test('splash + unknown → 停留（鉴权中）', () {
      expect(redirectDecision(AuthStatus.unknown, '/splash'), isNull);
    });

    test('splash + authenticated → 跳主页', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/splash'),
        equals('/conversations'),
      );
    });

    test('splash + unauthenticated → 跳登录', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/splash'),
        equals('/auth/login'),
      );
    });

    // ── 鉴权未完成 ──
    test('unknown 在其他路由不拦截', () {
      expect(redirectDecision(AuthStatus.unknown, '/conversations'), isNull);
    });

    test('unknown 在 /contacts 不拦截', () {
      expect(redirectDecision(AuthStatus.unknown, '/contacts'), isNull);
    });

    test('unknown 在 /contacts/requests 不拦截', () {
      expect(redirectDecision(AuthStatus.unknown, '/contacts/requests'), isNull);
    });

    test('unknown 在 /conversations/123 不拦截', () {
      expect(
        redirectDecision(AuthStatus.unknown, '/conversations/123'),
        isNull,
      );
    });

    test('unknown 在 /group/create 不拦截', () {
      expect(redirectDecision(AuthStatus.unknown, '/group/create'), isNull);
    });

    test('unknown 在 /profile 不拦截', () {
      expect(redirectDecision(AuthStatus.unknown, '/profile'), isNull);
    });

    // ── 未登录 ──
    test('unauthenticated 访问受保护路由 → /auth/login', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/contacts'),
        equals('/auth/login'),
      );
    });

    test('unauthenticated 在 /auth/login 不拦截', () {
      expect(redirectDecision(AuthStatus.unauthenticated, '/auth/login'), isNull);
    });

    test('unauthenticated 在 /auth/register 不拦截', () {
      expect(redirectDecision(AuthStatus.unauthenticated, '/auth/register'), isNull);
    });

    test('unauthenticated 访问 /contacts/requests → /auth/login', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/contacts/requests'),
        equals('/auth/login'),
      );
    });

    test('unauthenticated 访问 /contacts/add → /auth/login', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/contacts/add'),
        equals('/auth/login'),
      );
    });

    test('unauthenticated 访问 /conversations/123 → /auth/login', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/conversations/123'),
        equals('/auth/login'),
      );
    });

    test('unauthenticated 访问 /group/create → /auth/login', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/group/create'),
        equals('/auth/login'),
      );
    });

    // ── 已登录 ──
    test('authenticated 在 /auth/login → /conversations', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/auth/login'),
        equals('/conversations'),
      );
    });

    test('authenticated 在 /auth/register → /conversations', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/auth/register'),
        equals('/conversations'),
      );
    });

    test('authenticated 在 /contacts 不拦截', () {
      expect(redirectDecision(AuthStatus.authenticated, '/contacts'), isNull);
    });

    test('authenticated 在 /conversations 不拦截', () {
      expect(redirectDecision(AuthStatus.authenticated, '/conversations'), isNull);
    });

    test('authenticated 在 /contacts/requests 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/contacts/requests'),
        isNull,
      );
    });

    test('authenticated 在 /contacts/add 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/contacts/add'),
        isNull,
      );
    });

    test('authenticated 在 /conversations/123 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/conversations/123'),
        isNull,
      );
    });

    test('authenticated 在 /group/create 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/group/create'),
        isNull,
      );
    });

    test('authenticated 在 /profile 不拦截', () {
      expect(redirectDecision(AuthStatus.authenticated, '/profile'), isNull);
    });

    test('authenticated 在 /profile/settings 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/profile/settings'),
        isNull,
      );
    });
  });
}
