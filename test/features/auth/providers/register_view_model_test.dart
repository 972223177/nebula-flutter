import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import "package:nebula_flutter/core/services/grpc/grpc_engine.dart";
import "package:nebula_flutter/features/chat/providers/connection_provider.dart";
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/auth/providers/register_view_model.dart';

class FakeAuthRepository3 implements AuthRepository {
  bool _registerShouldThrow = false;

  void mockRegisterFailure() {
    _registerShouldThrow = true;
  }

  void mockRegisterSuccess() {
    _registerShouldThrow = false;
  }

  @override
  Future<String> login(String username, String password) async => 'token';

  @override
  Future<String> register({
    required String username,
    required String password,
    required String nickname,
  }) async {
    if (_registerShouldThrow) throw Exception('注册失败');
    return 'register-token';
  }

  @override
  Future<String> tokenReconnect(String token) async => 'token';
}

class FakeTokenManager3 implements TokenManager {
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


ProviderContainer createRegisterContainer({
  required FakeAuthRepository3 repo,
}) {
  return ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      tokenManagerProvider.overrideWithValue(FakeTokenManager3()),
      grpcEngineProvider.overrideWithValue(FakeMinimalGrpcEngine()),
    ],
  );
}

void main() {
  group('RegisterViewModel', () {
    test('build 返回 RegisterPageIdle', () {
      final container =
          createRegisterContainer(repo: FakeAuthRepository3());
      expect(container.read(registerViewModelProvider), isA<RegisterPageIdle>());
      container.dispose();
    });

    test('register 失败时状态变为 RegisterPageError', () async {
      final repo = FakeAuthRepository3();
      final container = createRegisterContainer(repo: repo);
      repo.mockRegisterFailure();

      await container.read(registerViewModelProvider.notifier).register(
            username: 'newuser',
            password: 'pass123',
            nickname: 'New User',
          );

      final state = container.read(registerViewModelProvider);
      expect(state, isA<RegisterPageError>());
      expect((state as RegisterPageError).message, contains('注册失败'));
      container.dispose();
    });

    test('register 成功时全局 AuthNotifier 变为 AuthAuthenticated', () async {
      final repo = FakeAuthRepository3();
      final container = createRegisterContainer(repo: repo);

      await container.read(registerViewModelProvider.notifier).register(
            username: 'newuser',
            password: 'pass123',
            nickname: 'New User',
          );

      expect(
        container.read(authNotifierProvider),
        isA<AuthAuthenticated>(),
      );
      container.dispose();
    });

    test('重新注册后 Error 被 Loading 覆盖', () async {
      final repo = FakeAuthRepository3();
      final container = createRegisterContainer(repo: repo);

      // 第一次注册失败
      repo.mockRegisterFailure();
      await container.read(registerViewModelProvider.notifier).register(
            username: 'newuser',
            password: 'pass123',
            nickname: 'New User',
          );
      expect(container.read(registerViewModelProvider), isA<RegisterPageError>());

      // 第二次注册：state 变为 Loading，自然覆盖 Error
      repo.mockRegisterSuccess();
      final future = container.read(registerViewModelProvider.notifier).register(
            username: 'newuser',
            password: 'pass123',
            nickname: 'New User',
          );
      expect(container.read(registerViewModelProvider), isA<RegisterPageLoading>());
      await future;

      container.dispose();
    });
  });
}
