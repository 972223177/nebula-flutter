import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/auth_state.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/auth/token_manager_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest_version_hash_store.dart';
import 'package:nebula_flutter/core/services/llm/tools_version_hash_store.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';

// 2026-08-15：AuthState / tokenManagerProvider 已下沉 core，re-export 使既有
// feature 消费方（import 本文件拿 AuthState/tokenManagerProvider）无需逐个改。
export 'package:nebula_flutter/core/services/auth/auth_state.dart';
export 'package:nebula_flutter/core/services/auth/token_manager_provider.dart';

// ==========================================================================
// Providers
// ==========================================================================

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  final tokenManager = ref.watch(tokenManagerProvider);
  final deviceManager = ref.watch(deviceManagerProvider);
  final userInfoDao = ref.watch(userInfoDaoProvider);
  return AuthRepository(
    codec: codec,
    tokenManager: tokenManager,
    deviceManager: deviceManager,
    userInfoDao: userInfoDao,
    // 登录/注册/token 重连成功后，把服务端下发的工具清单版本哈希写入 store，
    // 供 NebulaServiceRegistry 驱动工具列表缓存刷新（推理前不再每次调 tools/list）。
    onToolsVersionHash: (hash) =>
        ref.read(toolsVersionHashStoreProvider.notifier).update(hash),
    // 同样把 Skill Manifest 版本哈希写入 store，供 ManifestSkillRegistry 驱动
    // skill 缓存刷新（与 tools_version_hash 同模式）。
    onSkillsVersionHash: (hash) =>
        ref.read(skillManifestVersionHashStoreProvider.notifier).update(hash),
  );
});

// ==========================================================================
// AuthNotifier — 全局认证状态
// ==========================================================================

class AuthNotifier extends Notifier<AuthState> {
  late final TokenManager _tokenManager;

  /// 防止 [checkAuth] 并发重入：启动微任务与前台恢复守卫可能同时触发，
  /// 入口幂等避免重复 refresh（A1）。
  bool _isChecking = false;

  @override
  AuthState build() {
    _tokenManager = ref.read(tokenManagerProvider);
    return const AuthInitial();
  }

  /// TokenService 内部回调：token 操作成功 → 认证态。
  /// 不暴露裸 setter，仅开放两个特定转换。
  void authSucceeded() => state = const AuthAuthenticated();
  void authFailed() => state = const AuthUnauthenticated();

  /// 检查 Token 是否有效 → 委托 [TokenService.refresh]。
  ///
  /// 入口幂等：并发重入直接跳过，避免启动与前台恢复重复触发 refresh。
  Future<void> checkAuth() async {
    if (_isChecking) return;
    _isChecking = true;
    try {
      final token = _tokenManager.getToken();
      if (token != null && !_tokenManager.isTokenExpired()) {
        state = const AuthLoading();
        await ref.read(tokenServiceProvider.notifier).refresh();
        return;
      }
      state = const AuthUnauthenticated();
    } finally {
      _isChecking = false;
    }
  }

  /// 登录/注册成功后 → 委托 [TokenService.establish]。
  Future<void> markAuthenticated({required String token}) async {
    await ref.read(tokenServiceProvider.notifier).establish(token);
  }

  /// 登出 → 委托 [TokenService.revoke]。
  Future<void> logout() async {
    // D-07: 用户主动登出 -> sendLogoutRpc=true 调 user/logout RPC
    await ref.read(tokenServiceProvider.notifier).revoke(sendLogoutRpc: true);
  }

  /// Token 失效回调（服务端推送强制登出）→ 委托 [TokenService.revoke]。
  Future<void> onTokenInvalid() async {
    // D-07: 服务端 LOGOUT push 触发 -> sendLogoutRpc=false 跳过 RPC
    await ref.read(tokenServiceProvider.notifier).revoke(sendLogoutRpc: false);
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
