import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import "package:nebula_flutter/core/services/grpc/grpc_engine.dart";
import "package:nebula_flutter/features/chat/providers/connection_provider.dart";
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';

// 复用 auth_provider_test.dart 中的 Fakes
class FakeAuthRepository2 implements AuthRepository {
  bool _loginShouldThrow = false;
  String? _loginResult;

  void mockLoginSuccess(String token) {
    _loginResult = token;
    _loginShouldThrow = false;
  }

  void mockLoginFailure() {
    _loginShouldThrow = true;
  }

  @override
  Future<String> login(String username, String password) async {
    if (_loginShouldThrow) throw Exception('登录失败');
    return _loginResult ?? 'token';
  }

  @override
  Future<String> register(
          {required username, required password, required nickname}) async =>
      'token';

  @override
  Future<String> tokenReconnect(String token) async => 'token';
}

class FakeTokenManager2 implements TokenManager {
  @override
  Future<void> saveToken(String token) async {}

  @override
  String? getToken() => null;

  @override
  bool hasToken() => false;

  @override
  bool isTokenExpired() => false;

  @override
  Future<void> clearToken() async {}

  @override
  Future<void> saveUserId(int userId) async {}

  @override
  int? getCurrentUserId() => null;
}

class FakeMinimalGrpcEngine extends GrpcEngine {
  @override void updateToken(String t) {}
  @override Future<void> connect({bool waitConnected = false}) async {}
  @override Future<void> disconnect() async {}
  @override bool get isConnected => true;
}


ProviderContainer createLoginContainer({
  required FakeAuthRepository2 repo,
}) {
  return ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      tokenManagerProvider.overrideWithValue(FakeTokenManager2()),
      grpcEngineProvider.overrideWithValue(FakeMinimalGrpcEngine()),
    ],
  );
}

void main() {
  group('LoginViewModel', () {
    test('build 返回 LoginPageIdle', () {
      final container =
          createLoginContainer(repo: FakeAuthRepository2());
      expect(container.read(loginViewModelProvider), isA<LoginPageIdle>());
      container.dispose();
    });

    test('login 失败时状态变为 LoginPageError', () async {
      final repo = FakeAuthRepository2();
      final container = createLoginContainer(repo: repo);
      repo.mockLoginFailure();

      await container
          .read(loginViewModelProvider.notifier)
          .login('test', 'pass');

      final state = container.read(loginViewModelProvider);
      expect(state, isA<LoginPageError>());
      expect((state as LoginPageError).message, contains('登录失败'));
      container.dispose();
    });

    test('login 成功时全局 AuthNotifier 变为 AuthAuthenticated', () async {
      final repo = FakeAuthRepository2();
      final container = createLoginContainer(repo: repo);
      repo.mockLoginSuccess('test-token');

      await container
          .read(loginViewModelProvider.notifier)
          .login('test', 'pass');

      expect(
        container.read(authNotifierProvider),
        isA<AuthAuthenticated>(),
      );
      container.dispose();
    });

    test('重新登录后 Error 被 Loading 覆盖', () async {
      final repo = FakeAuthRepository2();
      final container = createLoginContainer(repo: repo);

      // 第一次登录失败
      repo.mockLoginFailure();
      await container
          .read(loginViewModelProvider.notifier)
          .login('test', 'pass');
      expect(container.read(loginViewModelProvider), isA<LoginPageError>());

      // 第二次登录：state 变为 Loading，自然覆盖 Error
      repo.mockLoginSuccess('token');
      final future = container
          .read(loginViewModelProvider.notifier)
          .login('test', 'pass');
      // 同步检查：已进入 Loading
      expect(container.read(loginViewModelProvider), isA<LoginPageLoading>());
      await future;

      container.dispose();
    });
  });
}
