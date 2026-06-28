import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_status.dart';
import '../../../core/error/app_exceptions.dart';
import '../../../core/services/app_init.dart';
import '../../../core/services/auth/token_manager.dart';
import '../../../core/services/grpc/grpc_codec_provider.dart';
import '../../../core/utils/nebula_logger.dart';
import '../../../core/utils/providers.dart';
import '../../chat/providers/connection_provider.dart';
import '../data/repositories/auth_repository.dart';

// ==========================================================================
// 全局认证状态（仅关注"是否已登录"，不关心页面级错误）
// ==========================================================================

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

class AuthAuthenticated extends AuthState {
  const AuthAuthenticated();
}

// ==========================================================================
// Providers
// ==========================================================================

final tokenManagerProvider = Provider<TokenManager>((ref) {
  return AppInit.tokenManager;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  final tokenManager = ref.watch(tokenManagerProvider);
  final deviceManager = ref.watch(deviceManagerProvider);
  return AuthRepository(
    codec: codec,
    tokenManager: tokenManager,
    deviceManager: deviceManager,
  );
});

// ==========================================================================
// AuthNotifier — 全局认证状态
// ==========================================================================

class AuthNotifier extends Notifier<AuthState> {
  late final AuthRepository _repository;
  late final TokenManager _tokenManager;

  @override
  AuthState build() {
    _repository = ref.read(authRepositoryProvider);
    _tokenManager = ref.read(tokenManagerProvider);
    return const AuthInitial();
  }

  /// 检查 Token 是否有效。
  /// 生产环境由 [build] 自动触发；测试可显式调用。
  Future<void> checkAuth() async {
    final token = _tokenManager.getToken();
    if (token != null && !_tokenManager.isTokenExpired()) {
      state = const AuthLoading();
      try {
        final newToken = await _repository.tokenReconnect(token);
        // 服务器可能不返回新 token（未刷新场景），此时用旧 token 兜底
        final effectiveToken = newToken.isNotEmpty ? newToken : token;
        ref.read(grpcEngineProvider).updateToken(effectiveToken);
        state = const AuthAuthenticated();
      } on UnauthorizedException {
        await _tokenManager.clearToken();
        ref.read(grpcEngineProvider).updateToken('');
        state = const AuthUnauthenticated();
      } catch (e) {
        _syncTokenLog.warning('checkAuth tokenReconnect 失败（可能为网络错误）: $e');
        state = const AuthUnauthenticated();
      }
    } else {
      state = const AuthUnauthenticated();
    }
  }

  static final _syncTokenLog = NebulaLogger('AuthNotifier');

  /// 由页面 ViewModel 在登录/注册成功后调用，标记已认证。
  /// [token] 是登录/注册返回的 token，写入引擎 + 断开旧流 + 用新 token 重连。
  /// 必须 await 全流程完成再设认证态，否则首页请求时连接尚未就绪。
  Future<void> markAuthenticated({required String token}) async {
    final engine = ref.read(grpcEngineProvider);
    engine.updateToken(token);
    try {
      await engine.disconnect();
    } catch (_) {}
    await engine.connect();
    _syncTokenLog.info('Token 已同步到 GrpcEngine 并重建连接');
    state = const AuthAuthenticated();
  }

  /// 登出：清除 Token + 清空引擎认证 + 断开 gRPC 连接。
  Future<void> logout() async {
    await _tokenManager.clearToken();

    // 清空引擎 token 并断开旧流，避免残留认证信息与新登录冲突
    try {
      final engine = ref.read(grpcEngineProvider);
      engine.updateToken(''); // 清空 _token
      await engine.disconnect();
    } catch (_) {}

    state = const AuthUnauthenticated();
  }

  /// Token 失效回调（服务端推送强制登出）。
  Future<void> onTokenInvalid() async {
    await _tokenManager.clearToken();

    try {
      final engine = ref.read(grpcEngineProvider);
      engine.updateToken('');
      await engine.disconnect();
    } catch (_) {}

    state = const AuthUnauthenticated();
  }
}

final authNotifierProvider =
    NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

/// 从 [AuthState] 推导 [AuthStatus]，供 AuthGuard 使用。
final authStatusProvider = Provider<AuthStatus>((ref) {
  final authState = ref.watch(authNotifierProvider);
  return switch (authState) {
    AuthInitial() || AuthLoading() => AuthStatus.unknown,
    AuthAuthenticated() => AuthStatus.authenticated,
    AuthUnauthenticated() => AuthStatus.unauthenticated,
  };
});
