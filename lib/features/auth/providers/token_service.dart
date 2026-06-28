import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exceptions.dart';
import '../../../core/services/grpc/grpc_engine.dart';
import '../../../core/utils/nebula_logger.dart';
import '../../chat/providers/connection_provider.dart';
import 'auth_provider.dart';

/// 统一 Token 操作入口。
///
/// 所有 Token 生命周期收敛为 3 个方法：
/// - [refresh]：刷新现有 token（启动鉴权 / 运行时 1101）
/// - [establish]：建立新 session（登录/注册成功后）
/// - [revoke]：吊销 session（登出 / 服务端推送强制登出）
///
/// ## 竞态保护
/// [refresh] 内部用 [_isRefreshing] 防止并发 tokenReconnect。
class TokenService extends Notifier<void> {
  static final _log = NebulaLogger('TokenService');

  bool _isRefreshing = false;

  @override
  void build() {}

  // ──────── 模式 A：刷新现有 Token ────────

  /// 尝试用已保存的 token 刷新会话。
  ///
  /// 成功 → 更新引擎 token + AuthAuthenticated。
  /// 1101 → 清除 token + AuthUnauthenticated。
  /// 网络错误 → 仅设 AuthUnauthenticated（不删 token，下次启动可重试）。
  ///
  /// 用于 [AuthNotifier.checkAuth] 和 [TokenService.handleTokenInvalid]。
  Future<void> refresh() async {
    if (_isRefreshing) {
      _log.info('Token 刷新已在进行中，跳过');
      return;
    }
    _isRefreshing = true;
    try {
      final tokenMgr = ref.read(tokenManagerProvider);
      final oldToken = tokenMgr.getToken();
      if (oldToken == null || oldToken.isEmpty) {
        _log.info('refresh: 无已保存 token');
        await _failAuth(clearToken: false);
        return;
      }

      final repo = ref.read(authRepositoryProvider);
      try {
        final newToken = await repo.tokenReconnect(oldToken);
        final effective = newToken.isNotEmpty ? newToken : oldToken;
        _applyEngineToken(effective);
        ref.read(authNotifierProvider.notifier).setStateTo(const AuthAuthenticated());
      } on UnauthorizedException {
        await _failAuth(clearToken: true);
      } on ServerException catch (e) {
        // 服务端明确拒绝（如 1200 user not found / 1003 not found 等），
        // token 已无意义，清除后让用户重新登录。
        _log.warning('refresh tokenReconnect 被服务端拒绝: $e');
        await _failAuth(clearToken: true);
      } on Exception catch (e) {
        // 网络/DNS/timeout 等传输层错误：保留 token，下次启动可重试。
        _log.warning('refresh tokenReconnect 失败（可能为网络错误）: $e');
        await _failAuth(clearToken: false);
      }
    } finally {
      _isRefreshing = false;
    }
  }

  /// 业务请求 1101 时调用 — 与 [refresh] 完全同逻辑。
  /// [route] 是供 Repository 使用的便捷入口。
  Future<void> handleTokenInvalid() => refresh();

  // ──────── 模式 B：建立新 Session ────────

  /// 登录/注册成功后建立新 session。
  ///
  /// 写入 token → 断开旧流 → 用新 token 重连 → 等待连接就绪 → AuthAuthenticated。
  Future<void> establish(String token) async {
    final engine = ref.read(grpcEngineProvider);
    engine.updateToken(token);
    await _safeDisconnect(engine);
    await engine.connect();

    // 等待连接完全就绪（HTTP/2 ready + PONG），
    // 避免 AuthAuthenticated 后首页首请求时 _connected 仍为 false
    if (!engine.isConnected) {
      await engine.onConnectionStateChanged.firstWhere((c) => c).timeout(
            const Duration(seconds: 10),
            onTimeout: () {
              _log.warning('等待连接就绪超时 10s，继续认证');
              return true;
            },
          );
    }

    _log.info('Token 已同步到 GrpcEngine 并重建连接');
    ref.read(authNotifierProvider.notifier).setStateTo(const AuthAuthenticated());
  }

  // ──────── 模式 C：吊销 Session ────────

  /// 吊销当前 session（登出 / 强制登出）。
  ///
  /// 清除 token → 清空引擎 → 断开连接 → AuthUnauthenticated。
  Future<void> revoke() async {
    await ref.read(tokenManagerProvider).clearToken();

    final engine = ref.read(grpcEngineProvider);
    engine.updateToken('');
    await _safeDisconnect(engine);

    ref.read(authNotifierProvider.notifier).setStateTo(const AuthUnauthenticated());
  }

  // ──────── 内部工具 ────────

  void _applyEngineToken(String token) {
    ref.read(grpcEngineProvider).updateToken(token);
  }

  Future<void> _safeDisconnect(GrpcEngine engine) async {
    try { await engine.disconnect(); } catch (_) {}
  }

  Future<void> _failAuth({required bool clearToken}) async {
    if (clearToken) {
      await ref.read(tokenManagerProvider).clearToken();
    }
    ref.read(grpcEngineProvider).updateToken('');
    ref.read(authNotifierProvider.notifier).setStateTo(const AuthUnauthenticated());
  }

  // ──────── 便捷入口（供 Repository 使用） ────────

  static void route(Ref ref) {
    ref.read(tokenServiceProvider.notifier).handleTokenInvalid();
  }
}

final tokenServiceProvider =
    NotifierProvider<TokenService, void>(TokenService.new);
