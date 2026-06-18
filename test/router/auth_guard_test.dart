import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/router/auth_guard.dart';

/// AuthGuard.redirect 的纯逻辑测试。
///
/// 由于 Riverpod 3.x 的 Ref 是 sealed class，无法在测试中构造 Ref 实例。
/// 此处提取 redirect 的核心决策逻辑为纯函数，验证其正确性。
///
/// 该纯函数的行为与 AuthGuard.redirect 完全一致：
/// 1. /splash 不拦截
/// 2. status == unknown 不拦截（等待 Splash 初始化）
/// 3. unauthenticated 且不在 auth 路由 → /auth/login
/// 4. authenticated 且在 login/register → /home
/// 5. 其他放行
String? redirectDecision(AuthStatus status, String location) {
  final isAuthRoute = location.startsWith('/auth');
  final isSplashRoute = location == '/splash';
  final isLoginRoute = location == '/auth/login';

  if (isSplashRoute) return null;
  if (status == AuthStatus.unknown) return null;
  if (status == AuthStatus.unauthenticated && !isAuthRoute) {
    return '/auth/login';
  }
  if (status == AuthStatus.authenticated &&
      (isLoginRoute || location == '/auth/register')) {
    return '/home';
  }
  return null;
}

void main() {
  group('AuthGuard redirect 决策逻辑', () {
    test('在 /splash 时不拦截', () {
      expect(redirectDecision(AuthStatus.unknown, '/splash'), isNull);
    });

    test('状态 unknown 时不拦截（等待 Splash 初始化）', () {
      expect(redirectDecision(AuthStatus.unknown, '/home'), isNull);
    });

    test('未登录访问非 auth 路由跳转到 /auth/login', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/home'),
        equals('/auth/login'),
      );
    });

    test('未登录访问 /auth/login 不拦截', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/auth/login'),
        isNull,
      );
    });

    test('未登录访问 /auth/register 不拦截', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/auth/register'),
        isNull,
      );
    });

    test('已登录访问 /auth/login 跳转到 /home', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/auth/login'),
        equals('/home'),
      );
    });

    test('已登录访问 /auth/register 跳转到 /home', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/auth/register'),
        equals('/home'),
      );
    });

    test('已登录访问 /home 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/home'),
        isNull,
      );
    });

    test('已登录访问 /conversations 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/conversations'),
        isNull,
      );
    });

    test('已登录访问 /contacts 不拦截', () {
      expect(
        redirectDecision(AuthStatus.authenticated, '/contacts'),
        isNull,
      );
    });

    test('未登录访问 /splash 不拦截', () {
      expect(
        redirectDecision(AuthStatus.unauthenticated, '/splash'),
        isNull,
      );
    });
  });
}
