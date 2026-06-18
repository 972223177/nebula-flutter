import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_status.dart';
import '../../../core/error/app_exceptions.dart';
import '../../../core/services/auth/token_manager.dart';
import '../../../core/services/app_init.dart';
import '../../../core/services/grpc/grpc_codec_provider.dart';
import '../../../core/utils/providers.dart';
import '../data/repositories/auth_repository.dart';

/// 认证状态
sealed class AuthState {
  const AuthState();
}

class AuthInitial extends AuthState {
  const AuthInitial();
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated();
}

class AuthError extends AuthState {
  final String message;
  const AuthError(this.message);
}

class AuthAuthenticated extends AuthState {
  const AuthAuthenticated();
}

/// Provider：TokenManager
final tokenManagerProvider = Provider<TokenManager>((ref) {
  return AppInit.tokenManager;
});

/// Provider：AuthRepository
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  final tokenManager = ref.watch(tokenManagerProvider);
  final deviceManager = ref.watch(deviceManagerProvider);
  return AuthRepository(codec: codec, tokenManager: tokenManager, deviceManager: deviceManager);
});

/// AuthNotifier：认证状态管理（Riverpod 3.x Notifier）
class AuthNotifier extends Notifier<AuthState> {
  late final AuthRepository _repository;
  late final TokenManager _tokenManager;

  @override
  AuthState build() {
    _repository = ref.read(authRepositoryProvider);
    _tokenManager = ref.read(tokenManagerProvider);
    return const AuthInitial();
  }

  Future<void> checkAuth() async {
    final token = _tokenManager.getToken();
    if (token != null && !_tokenManager.isTokenExpired()) {
      state = const AuthLoading();
      try {
        await _repository.tokenReconnect(token);
        state = const AuthAuthenticated();
      } on UnauthorizedException {
        // Token 已失效（1101/1102），清 Token 并切到未登录态，由 AuthGuard 自动跳登录页
        await _tokenManager.clearToken();
        state = const AuthUnauthenticated();
      } catch (_) {
        // 其他错误（网络等），按未登录处理，等待后续重试
        state = const AuthUnauthenticated();
      }
    } else {
      state = const AuthUnauthenticated();
    }
  }

  Future<void> login(String username, String password) async {
    state = const AuthLoading();
    try {
      await _repository.login(username, password);
      state = const AuthAuthenticated();
    } on UnauthorizedException {
      // 极少见：服务端判定为 1101/1102。清 Token 并切到未登录态，由 AuthGuard 跳登录页
      await _tokenManager.clearToken();
      state = const AuthUnauthenticated();
    } catch (e) {
      state = AuthError('$e');
    }
  }

  Future<void> register({
    required String username,
    required String password,
    required String nickname,
  }) async {
    state = const AuthLoading();
    try {
      await _repository.register(username: username, password: password, nickname: nickname);
      state = const AuthAuthenticated();
    } on UnauthorizedException {
      // 极少见：服务端判定为 1101/1102。清 Token 并切到未登录态，由 AuthGuard 跳登录页
      await _tokenManager.clearToken();
      state = const AuthUnauthenticated();
    } catch (e) {
      state = AuthError('$e');
    }
  }

  Future<void> logout() async {
    await _tokenManager.clearToken();
    state = const AuthUnauthenticated();
  }

  Future<void> onTokenInvalid() async {
    await _tokenManager.clearToken();
    state = const AuthUnauthenticated();
  }
}

final authNotifierProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

/// 认证状态枚举 Provider（从 AuthState 推导 AuthStatus）
final authStatusProvider = Provider<AuthStatus>((ref) {
  final authState = ref.watch(authNotifierProvider);
  return switch (authState) {
    AuthInitial() || AuthLoading() => AuthStatus.unknown,
    AuthAuthenticated() => AuthStatus.authenticated,
    AuthUnauthenticated() || AuthError() => AuthStatus.unauthenticated,
  };
});
