import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';

/// 手动 Fake AuthRepository
class FakeAuthRepository implements AuthRepository {
  String? _loginResult;
  bool _loginShouldThrow = false;
  String? _registerResult;
  bool _registerShouldThrow = false;
  String? _reconnectResult;
  bool _reconnectShouldThrow = false;

  Completer<String>? _loginCompleter;

  void mockLoginSuccess(String token) {
    _loginResult = token;
    _loginShouldThrow = false;
    _loginCompleter = null;
  }

  void mockLoginFailure() {
    _loginShouldThrow = true;
    _loginCompleter = null;
  }

  /// 使 login 返回一个待完成的 Future，用于测试 loading 状态
  void mockLoginPending() {
    _loginCompleter = Completer<String>();
  }

  void completeLoginPending() {
    _loginCompleter?.complete('token');
  }

  void mockRegisterSuccess(String token) {
    _registerResult = token;
    _registerShouldThrow = false;
  }

  void mockRegisterFailure() {
    _registerShouldThrow = true;
  }

  void mockReconnectSuccess(String token) {
    _reconnectResult = token;
    _reconnectShouldThrow = false;
  }

  void mockReconnectFailure() {
    _reconnectShouldThrow = true;
  }

  @override
  Future<String> login(String username, String password) async {
    if (_loginShouldThrow) throw Exception('登录失败');
    if (_loginCompleter != null) return _loginCompleter!.future;
    return _loginResult ?? 'default-token';
  }

  @override
  Future<String> register({
    required String username,
    required String password,
    required String nickname,
  }) async {
    if (_registerShouldThrow) throw Exception('注册失败');
    return _registerResult ?? 'default-register-token';
  }

  @override
  Future<String> tokenReconnect(String token) async {
    if (_reconnectShouldThrow) throw Exception('连接失败');
    return _reconnectResult ?? 'new-token';
  }
}

/// 手动 Fake TokenManager
class FakeTokenManager implements TokenManager {
  String? _token;
  int? _savedAt;
  bool _forceExpired = false;
  bool _clearTokenCalled = false;

  bool get wasClearTokenCalled => _clearTokenCalled;

  void setToken(String? token, {bool expired = false}) {
    _token = token;
    _savedAt = token != null ? DateTime.now().millisecondsSinceEpoch : null;
    _forceExpired = expired;
  }

  @override
  Future<void> saveToken(String token) async {
    _token = token;
    _savedAt = DateTime.now().millisecondsSinceEpoch;
  }

  @override
  String? getToken() => _token;

  @override
  bool hasToken() => _token != null;

  @override
  Future<void> clearToken() async {
    _clearTokenCalled = true;
    _token = null;
    _savedAt = null;
  }

  @override
  bool isTokenExpired() {
    if (_forceExpired) return true;
    if (_savedAt == null) return true;
    final age = DateTime.now().millisecondsSinceEpoch - _savedAt!;
    return age > const Duration(days: 7).inMilliseconds;
  }

  // ---------- userId ----------

  @override
  Future<void> saveUserId(int userId) async {}

  @override
  int? getCurrentUserId() => null;

  // ---------- ----------
}

ProviderContainer createContainer({
  required FakeAuthRepository repo,
  required FakeTokenManager tokenMgr,
}) {
  return ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      tokenManagerProvider.overrideWithValue(tokenMgr),
    ],
  );
}

void main() {
  group('AuthNotifier', () {
    test('build 返回 AuthInitial', () {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      expect(container.read(authNotifierProvider), isA<AuthInitial>());
      container.dispose();
    });

    test('login 成功时状态变为 AuthAuthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      repo.mockLoginSuccess('test-token');
      await container.read(authNotifierProvider.notifier).login('test', 'pass');

      expect(container.read(authNotifierProvider), isA<AuthAuthenticated>());
      container.dispose();
    });

    test('login 失败时状态变为 AuthError', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      repo.mockLoginFailure();
      await container.read(authNotifierProvider.notifier).login('test', 'pass');

      final state = container.read(authNotifierProvider);
      expect(state, isA<AuthError>());
      expect((state as AuthError).message, contains('登录失败'));
      container.dispose();
    });

    test('register 成功时状态变为 AuthAuthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      repo.mockRegisterSuccess('register-token');
      await container.read(authNotifierProvider.notifier).register(
        username: 'newuser',
        password: 'pass123',
        nickname: 'New User',
      );

      expect(container.read(authNotifierProvider), isA<AuthAuthenticated>());
      container.dispose();
    });

    test('register 失败时状态变为 AuthError', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      repo.mockRegisterFailure();
      await container.read(authNotifierProvider.notifier).register(
        username: 'newuser',
        password: 'pass123',
        nickname: 'New User',
      );

      final state = container.read(authNotifierProvider);
      expect(state, isA<AuthError>());
      expect((state as AuthError).message, contains('注册失败'));
      container.dispose();
    });

    test('logout 清除 Token 后状态变为 AuthUnauthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      // 先登录
      repo.mockLoginSuccess('token');
      await container.read(authNotifierProvider.notifier).login('test', 'pass');
      expect(container.read(authNotifierProvider), isA<AuthAuthenticated>());

      // 登出
      await container.read(authNotifierProvider.notifier).logout();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      expect(tokenMgr.wasClearTokenCalled, isTrue);
      container.dispose();
    });

    test('onTokenInvalid 清除 Token 后状态变为 AuthUnauthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      await container.read(authNotifierProvider.notifier).onTokenInvalid();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      expect(tokenMgr.wasClearTokenCalled, isTrue);
      container.dispose();
    });

    test('checkAuth 在无 Token 时状态变为 AuthUnauthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      tokenMgr.setToken(null);
      await container.read(authNotifierProvider.notifier).checkAuth();

      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      container.dispose();
    });

    test('checkAuth 在 Token 过期时状态变为 AuthUnauthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      tokenMgr.setToken('expired-token', expired: true);
      await container.read(authNotifierProvider.notifier).checkAuth();

      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      container.dispose();
    });

    test('checkAuth 在有效 Token 且重连成功时变为 AuthAuthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      tokenMgr.setToken('valid-token');
      repo.mockReconnectSuccess('new-token');
      await container.read(authNotifierProvider.notifier).checkAuth();

      expect(container.read(authNotifierProvider), isA<AuthAuthenticated>());
      container.dispose();
    });

    test('checkAuth 在有效 Token 但重连失败时变为 AuthUnauthenticated',
        () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      tokenMgr.setToken('valid-token');
      repo.mockReconnectFailure();
      await container.read(authNotifierProvider.notifier).checkAuth();

      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      container.dispose();
    });

    test('login 立即设置 loading 状态', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      // 让 login 不立即返回
      repo.mockLoginPending();

      // 启动 login（不 await）
      container.read(authNotifierProvider.notifier).login('test', 'pass');

      // loading 状态应同步设置
      expect(container.read(authNotifierProvider), isA<AuthLoading>());

      // 完成 pending 操作以清理
      repo.completeLoginPending();
      await Future<void>.delayed(Duration.zero);
      container.dispose();
    });

    test('authStatusProvider 映射 AuthInitial → unknown', () {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      expect(
        container.read(authStatusProvider),
        equals(AuthStatus.unknown),
      );
      container.dispose();
    });

    test('authStatusProvider 映射 AuthAuthenticated → authenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      repo.mockLoginSuccess('token');
      await container.read(authNotifierProvider.notifier).login('test', 'pass');

      expect(
        container.read(authStatusProvider),
        equals(AuthStatus.authenticated),
      );
      container.dispose();
    });

    test('authStatusProvider 映射 AuthUnauthenticated → unauthenticated',
        () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      tokenMgr.setToken(null);
      await container.read(authNotifierProvider.notifier).checkAuth();

      expect(
        container.read(authStatusProvider),
        equals(AuthStatus.unauthenticated),
      );
      container.dispose();
    });

    test('authStatusProvider 映射 AuthError → unauthenticated', () async {
      final repo = FakeAuthRepository();
      final tokenMgr = FakeTokenManager();
      final container = createContainer(repo: repo, tokenMgr: tokenMgr);

      repo.mockLoginFailure();
      await container.read(authNotifierProvider.notifier).login('test', 'pass');

      expect(
        container.read(authStatusProvider),
        equals(AuthStatus.unauthenticated),
      );
      container.dispose();
    });
  });
}
