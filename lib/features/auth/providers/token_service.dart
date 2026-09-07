import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/utils/generation_guard.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/llm/tools_version_hash_store.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';

/// 统一 Token 操作入口。
///
/// ## 生命周期方法（3 个，线性互斥）
///
/// | 方法 | 触发时机 | auth 最终态 | 说明 |
/// |------|---------|-----------|------|
/// | [refresh] | 启动鉴权 / 运行时 1101 | AuthAuthenticated 或 AuthUnauthenticated | 用缓存 token 重连 |
/// | [establish] | 登录/注册成功后 | AuthAuthenticated | 直接用新 token 设认证态 |
/// | [revoke] | 登出 / 强制登出 | AuthUnauthenticated | 清 token + 断开 |
///
/// ## 竞态模型（generation 单调计数器）
///
/// ```
/// checkAuth → refresh() gen=1 ──────────────────── tokenReconnect 飞行中
///                                                      │
/// 用户 login 成功 → establish() gen=2                    │
///   → authSucceeded (同步)                               │
///                                                      │
///                               tokenReconnect 返回 ──→ _failAuth
///                               gen(2) ≠ captured(1) → 丢弃 ✅
/// ```
///
/// [establish] 递增 [_refreshGeneration]，让过期 refresh 在 `await` 恢复时自检失效，
/// 避免层层 boolean flag 守卫。
class TokenService extends Notifier<void> {
  static final _log = const NebulaLogger('TokenService');

  // ── 并发控制 ──

  /// 防止并发 refresh（tokenReconnect 飞行期间后续 refresh 跳过）。
  bool _isRefreshing = false;

  /// 单调递增「代际（epoch）」计数器——本类并发 / 竞态防护的核心。
  ///
  /// 问题背景：[refresh] 是异步的，执行中会经历 `tokenReconnect` 的网络往返
  /// （含多个 `await` 点）。在这段飞行时间内，用户可能已完成登录（[establish]）
  /// 或登出（[revoke]）。若 refresh 的迟到结果仍照常落地，就会把刚建立好的
  /// 认证态又打回失败，造成 auth 状态 flip-flop。
  ///
  /// 机制（代际 / epoch 守卫，非 boolean flag 守卫）：
  /// - [refresh] 在 *进入 `await` 之前* 先 `++_refreshGeneration` 并快照自己的
  ///   `gen`；
  /// - [establish] / [revoke] 一旦执行，立即 `++_refreshGeneration`，使所有尚在
  ///   飞的 refresh 快照瞬间失效；
  /// - refresh 在每个 `await` 恢复后调用 [_isStale] 比对：若 `gen != 当前值`
  ///   → 已被更新的生命周期事件取代 → 静默丢弃结果，**绝不改动 auth 状态**。
  ///
  /// 因此 establish / revoke 作为「更新的代际」总是获胜，过期的 refresh 结果被
  /// 丢弃；单一单调计数器天然表达「谁更晚发生谁优先」的时序语义，且无 boolean
  /// 守卫 flag 的漂移 / 漏置风险。
  ///
  /// 计数机制抽为通用工具 [GenerationGuard]（`core/utils`，ModelProvider /
  /// OutputFilter 同型守卫共用），本类保留日志增强的 [_isStale] 包装。
  final GenerationGuard _guard = GenerationGuard();

  @override
  void build() {}

  // ════════════════════════════════════════════════════════════════
  // 模式 A：刷新现有 Token
  // ════════════════════════════════════════════════════════════════

  /// 尝试用已保存的 token 刷新会话。
  ///
  /// 成功 → 新 token 写回 TokenManager（连接层发送时实时拉取）+ AuthAuthenticated。
  /// 1101 → 清除 token + AuthUnauthenticated。
  /// 已被 establish 取代 → 静默丢弃（generation 不匹配）。
  /// 网络错误 → 仅设 AuthUnauthenticated（不删 token，下次可重试）。
  Future<void> refresh() async {
    if (_isRefreshing) {
      _log.info('Token 刷新已在进行中，跳过');
      return;
    }

    // 已是未认证态 → 无需刷新
    if (ref.read(authStatusProvider) == AuthStatus.unauthenticated) {
      _log.info('refresh: 当前已是未认证状态，跳过');
      return;
    }

    final gen = _guard.next();
    _isRefreshing = true;
    try {
      final tokenMgr = ref.read(tokenManagerProvider);
      final oldToken = tokenMgr.getToken();
      if (oldToken == null || oldToken.isEmpty) {
        _log.info('refresh: 无已保存 token');
        if (_isStale(gen)) return;
        await _failAuth(clearToken: false);
        return;
      }

      final repo = ref.read(authRepositoryProvider);
      try {
        await repo.tokenReconnect(oldToken);
        if (_isStale(gen)) return;
        // 新 token 已通过 AuthRepository.tokenReconnect 写回 TokenManager，
        // 连接层（GrpcCaller）在发送时实时拉取，无需主动 push 到连接层。
        ref.read(authNotifierProvider.notifier).authSucceeded();
      } on UnauthorizedException {
        if (_isStale(gen)) return;
        await _failAuth(clearToken: true);
      } on ServerException catch (e) {
        if (_isStale(gen)) return;
        _log.warning('refresh tokenReconnect 被服务端拒绝: code=${e.code} msg=${e.message}');
        TopNotification.showError(_serverErrorMessage(e));
        await _failAuth(clearToken: true);
      } on Exception catch (e) {
        if (_isStale(gen)) return;
        _log.warning('refresh tokenReconnect 失败: ${e.runtimeType}: $e');
        TopNotification.showError('网络异常，请检查连接后重试');
        await _failAuth(clearToken: false);
      }
    } finally {
      _isRefreshing = false;
    }
  }

  /// 业务请求 1101 时调用 — 与 [refresh] 完全同逻辑。
  Future<void> handleTokenInvalid() => refresh();

  // ════════════════════════════════════════════════════════════════
  // 模式 B：建立新 Session（纯同步，无竞态窗口）
  // ════════════════════════════════════════════════════════════════

  /// 登录/注册成功后建立新 session。
  ///
  /// 设计要点：
  /// - **不调用 disconnect/connect** — token 是请求级 metadata，当原请求
  ///   已携带 `authorization` 键时由连接层（GrpcCaller）刷新为最新 token，无需重连。
  /// - **递增 generation** — 让还在飞的 [refresh] 自检过期并丢弃结果，
  ///   从根本上消除 refresh↔establish 的 auth 状态 flip-flop。
  /// - **同步完成** — 无 `await`，无竞态窗口。
  Future<void> establish(String token) {
    // 递增 generation → 还在飞的 refresh 从此过时
    _guard.invalidate();
    // token 已由 AuthRepository 写回 TokenManager，连接层发送时实时拉取。
    ref.read(authNotifierProvider.notifier).authSucceeded();
    _log.info('Token 已通过 TokenManager 注册，连接层发送时实时拉取');
    return Future.value();
  }

  // ════════════════════════════════════════════════════════════════
  // 模式 C：吊销 Session
  // ════════════════════════════════════════════════════════════════

  /// 吊销当前 session（登出 / 强制登出）。
  ///
  /// 清 token + 标记 auth 失败 + 强制重连丢弃旧 session 关联的 gRPC 流。
  /// 不销毁 isolate —— [forceReconnect] 复用现有 isolate 仅重建 ClientChannel。
  Future<void> revoke({bool sendLogoutRpc = false}) async {
    _guard.invalidate();
    if (sendLogoutRpc) {
      try {
        await ref.read(authRepositoryProvider).logout();
      } catch (e) {
        _log.warning('user/logout RPC 失败（继续本地清理 + 切流）: $e');
      }
    }
    await ref.read(tokenManagerProvider).clearToken();
    // 同时清本地用户资料缓存，避免同 uid 重登读到旧昵称/头像。
    await ref.read(userInfoDaoProvider).clear();
    // 清工具清单版本哈希：登出后缓存应失效，下次登录以新 hash 为准重新刷新。
    ref.read(toolsVersionHashStoreProvider.notifier).clear();
    // 清 token 后连接层实时拉取得到 null，无需主动 push 空串。
    ref.read(authNotifierProvider.notifier).authFailed();
    // 主动断开旧 session 的流并立即重连（跳过 60s 宽限期），
    // 避免下次登录请求跑在已吊销的流上被服务端 DISCONNECT → 超时。
    // 硬重置（ReconnectReason.hardReset）：登出后不触发离线补偿。
    ref.read(grpcConnectionProvider).forceReconnect(reason: ReconnectReason.hardReset);
  }

  // ════════════════════════════════════════════════════════════════
  // 内部
  // ════════════════════════════════════════════════════════════════

  /// 当前 generation 是否已过期（被后续 establish/revoke 取代）。
  bool _isStale(int capturedGen) {
    if (_guard.isStale(capturedGen)) {
      _log.info('refresh generation $capturedGen 已过期，丢弃结果');
      return true;
    }
    return false;
  }

  /// 设置 AuthUnauthenticated，不清除连接层（GrpcConnection）的连接。
  ///
  /// 仅在 generation 仍然有效时执行。
  Future<void> _failAuth({required bool clearToken}) async {
    if (clearToken) {
      await ref.read(tokenManagerProvider).clearToken();
    }
    // token 清除后连接层实时拉取得到 null，无需主动 push 空串。
    ref.read(authNotifierProvider.notifier).authFailed();
  }

  // ════════════════════════════════════════════════════════════════
  // 错误消息
  // ════════════════════════════════════════════════════════════════

  /// 仅用于 [refresh] tokenReconnect 路径的提示语，与登录页的 1200 语义不同：
  /// 缓存的 token 对应 session 可能已过期/销毁，不是"账号不存在"。
  static String _serverErrorMessage(ServerException e) => switch (e.code) {
        1200 => '会话已过期，请重新登录',
        _    => e.message,
      };

  // ════════════════════════════════════════════════════════════════
  // 便捷入口（供 Repository 使用）
  // ════════════════════════════════════════════════════════════════

  static void route(Ref ref) {
    ref.read(tokenServiceProvider.notifier).handleTokenInvalid();
  }
}

final tokenServiceProvider =
    NotifierProvider<TokenService, void>(TokenService.new);
