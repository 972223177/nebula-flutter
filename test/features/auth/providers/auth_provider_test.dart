import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/providers/connection_provider.dart';

// ==========================================================================
// Fakes
// ==========================================================================

class FakeAuthRepository implements AuthRepository {
  bool _reconnectShouldThrow = false;
  String? _reconnectResult;

  void mockReconnectSuccess(String token) {
    _reconnectResult = token;
    _reconnectShouldThrow = false;
  }

  void mockReconnectFailure() => _reconnectShouldThrow = true;

  @override
  Future<String> login(String u, String p) async => 'token';

  @override
  Future<String> register({
    required String username,
    required String password,
    required String nickname,
  }) async => 'token';

  @override
  Future<String> tokenReconnect(String token) async {
    if (_reconnectShouldThrow) throw Exception('连接失败');
    return _reconnectResult ?? 'new-token';
  }
}

class FakeGrpcEngine extends GrpcEngine {
  @override void updateToken(String t) {}
  @override Future<void> connect({bool waitConnected = false}) async {}
  @override Future<void> disconnect() async {}
  @override bool get isConnected => true;
}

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
  Future<void> saveToken(String t) async {
    _token = t;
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
  }

  @override
  bool isTokenExpired() {
    if (_forceExpired) return true;
    if (_savedAt == null) return true;
    return DateTime.now().millisecondsSinceEpoch - _savedAt! >
        7 * 24 * 3600 * 1000;
  }

  @override
  Future<void> saveUserId(int uid) async {}
  @override
  int? getCurrentUserId() => null;
}

// ==========================================================================
// Tests
// ==========================================================================

void main() {
  group('AuthNotifier', () {
    test('build 返回 AuthInitial', () {
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(FakeTokenManager()),
      ]);
      expect(container.read(authNotifierProvider), isA<AuthInitial>());
      container.dispose();
    });

    test('logout 清除 Token', () async {
      final tokenMgr = FakeTokenManager();
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).logout();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      expect(tokenMgr.wasClearTokenCalled, isTrue);
      container.dispose();
    });

    test('onTokenInvalid 清除 Token', () async {
      final tokenMgr = FakeTokenManager();
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).onTokenInvalid();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      expect(tokenMgr.wasClearTokenCalled, isTrue);
      container.dispose();
    });

    test('markAuthenticated → AuthAuthenticated', () async {
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(FakeTokenManager()),
      ]);
      await container.read(authNotifierProvider.notifier).markAuthenticated(token: "test-token");
      expect(container.read(authNotifierProvider), isA<AuthAuthenticated>());
      container.dispose();
    });

    test('checkAuth 无 Token → unauthenticated', () async {
      final tokenMgr = FakeTokenManager();
      tokenMgr.setToken(null);
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).checkAuth();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      container.dispose();
    });

    test('checkAuth Token 过期 → unauthenticated', () async {
      final tokenMgr = FakeTokenManager();
      tokenMgr.setToken('expired', expired: true);
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).checkAuth();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      container.dispose();
    });

    test('checkAuth 重连成功 → authenticated', () async {
      final tokenMgr = FakeTokenManager();
      tokenMgr.setToken('valid');
      final repo = FakeAuthRepository();
      repo.mockReconnectSuccess('new-token');
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).checkAuth();
      expect(container.read(authNotifierProvider), isA<AuthAuthenticated>());
      container.dispose();
    });

    test('checkAuth 重连失败 → unauthenticated', () async {
      final tokenMgr = FakeTokenManager();
      tokenMgr.setToken('valid');
      final repo = FakeAuthRepository();
      repo.mockReconnectFailure();
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).checkAuth();
      expect(container.read(authNotifierProvider), isA<AuthUnauthenticated>());
      container.dispose();
    });
  });

  group('authStatusProvider 映射', () {
    test('AuthInitial → unknown', () {
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(FakeTokenManager()),
      ]);
      expect(container.read(authStatusProvider), equals(AuthStatus.unknown));
      container.dispose();
    });

    test('AuthAuthenticated → authenticated', () async {
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(FakeTokenManager()),
      ]);
      await container.read(authNotifierProvider.notifier).markAuthenticated(token: "test-token");
      expect(
        container.read(authStatusProvider),
        equals(AuthStatus.authenticated),
      );
      container.dispose();
    });

    test('AuthUnauthenticated → unauthenticated', () async {
      final tokenMgr = FakeTokenManager();
      tokenMgr.setToken(null);
      final container = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        grpcEngineProvider.overrideWithValue(FakeGrpcEngine()),
        tokenManagerProvider.overrideWithValue(tokenMgr),
      ]);
      await container.read(authNotifierProvider.notifier).checkAuth();
      expect(
        container.read(authStatusProvider),
        equals(AuthStatus.unauthenticated),
      );
      container.dispose();
    });
  });
}
