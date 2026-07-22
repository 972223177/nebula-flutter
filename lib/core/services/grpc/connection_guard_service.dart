import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/auth/providers/auth_provider.dart';
import '../../../features/chat/providers/connection_provider.dart';
import '../../constants/auth_status.dart';
import '../../utils/nebula_logger.dart';
import '../../widgets/top_notification.dart';
import 'app_lifecycle_notifier.dart';
import 'grpc_engine.dart';
import 'grpc_isolate_event.dart';

/// [ConnectionGuardService] 的 Riverpod Provider。
///
/// 在 [main.dart] 中通过 eager-read 启动，跟随 [ProviderContainer] 生命周期。
final connectionGuardProvider = Provider<ConnectionGuardService>((ref) {
  final service = ConnectionGuardService(ref);
  ref.onDispose(() => service.dispose());
  return service;
});

/// 前台恢复时的自动重连与认证守卫。
///
/// 监听应用生命周期，在从后台恢复到前台时检测 gRPC 连接状态：
/// - 已连接 → 跳过
/// - 断开 → 强制重连 → 等待 connected → 重新认证 → 通知用户
///
/// ## 设计铁律
/// - 不缓存请求：断连期间的请求按现有机制正常失败返回 error，
///   重连后由 [ReconnectCompensationService] 自动补偿数据
/// - 不修改 [GrpcEngine] / [GrpcCodec]：本服务完全使用现有公开 API
/// - 防重入：[_isRecovering] 守卫快速前台/后台切换场景
class ConnectionGuardService {
  static final _log = const NebulaLogger('ConnectionGuard');

  final Ref _ref;

  /// 防重入守卫：快速前台/后台切换时只执行一次恢复流程。
  bool _isRecovering = false;

  ConnectionGuardService(this._ref) {
    _start();
  }

  /// 订阅生命周期变化。
  void _start() {
    _ref.listen<AppLifecycleState?>(appLifecycleNotifierProvider, (prev, next) {
      if (prev == AppLifecycleState.paused && next == AppLifecycleState.resumed) {
        _handleForeground();
      }
    });
  }

  /// 前台恢复主流程（L3：信任但不假设）。
  ///
  /// 旧实现：完全信任 [GrpcEngine.isConnected]，陈旧 true → 跳过 → 30s timeout
  /// 新实现：见下方流程图
  ///
  /// 流程：
  /// ```
  /// ┌─ 已 connected?
  /// │  ├─ yes: PING 探活 5s 内等 PONG
  /// │  │  ├─ 收到 → 连接活, 仍跑 checkAuth (token 可能过期)
  /// │  │  └─ 超时 → needReconnect = true, 落到下面强制重连
  /// │  └─ no:  needReconnect = true
  /// │
  /// ├─ needReconnect?
  /// │  └─ yes: forceReconnect + 等 connected/fatal(15s) + checkAuth + 通知
  /// │
  /// └─ 终态: TopNotification
  /// ```
  ///
  /// 关键设计：
  /// 1. "先订阅,再发包" — broadcast stream 不缓存历史事件,若订阅晚于发包则 PONG 丢失
  /// 2. PING 探活不绕过状态机,isolate 内部守卫仅在 established 态生效
  /// 3. 探活成功仍需 checkAuth —— 连接活 ≠ token 有效
  Future<void> _handleForeground() async {
    if (_isRecovering) {
      _log.info('前台恢复: 恢复流程已在执行中，跳过');
      return;
    }

    final engine = _ref.read(grpcEngineProvider);
    bool needReconnect = !engine.isConnected;

    // ── L3: 已 connected 时主动 PING 探活 ──
    if (engine.isConnected) {
      _log.info('前台恢复: 启动 PING 探活');
      try {
        // 先订阅,再发包 — 避免 broadcast 流竞态丢事件
        final pongFuture = engine.onPongEvent.first
            .timeout(const Duration(seconds: 5));
        engine.sendPingForProbe();
        await pongFuture;
        _log.info('前台恢复: 探活成功, 连接活');
      } on TimeoutException {
        _log.warning('前台恢复: 探活超时(5s), 标记需重连');
        needReconnect = true;
      } catch (e, st) {
        _log.error('前台恢复: 探活异常: $e', error: e, stackTrace: st);
        needReconnect = true;
      }
    }

    // ── 探活成功但需重认证 ──
    if (!needReconnect) {
      await _ref.read(authNotifierProvider.notifier).checkAuth();
      final authStatus = _ref.read(authStatusProvider);
      if (authStatus == AuthStatus.authenticated) {
        _log.info('前台恢复: 认证有效, 无需重连');
      } else {
        _log.warning('前台恢复: 认证失败 (状态=$authStatus)');
        TopNotification.showError('身份验证失败，请重新登录');
      }
      return;
    }

    // ── 需要重连 ──
    _isRecovering = true;
    _log.info('前台恢复: 开始强制重连');

    try {
      // ── Step 1: 先订阅，再触发重连 ──
      // broadcast stream 不缓存历史事件，若重连在订阅前完成则 connected 事件丢失。
      final eventFuture = engine.onConnectionEvent
          .firstWhere(
            (e) =>
                e.type == ConnectionStateType.connected ||
                e.type == ConnectionStateType.fatal,
          )
          .timeout(const Duration(seconds: 15));

      // ── Step 2: 强制重连（绕过退避、限流） ──
      engine.forceReconnect();

      // ── Step 3: 等待连接结果 ──
      final event = await eventFuture;

      if (event.type == ConnectionStateType.fatal) {
        _log.error('前台恢复: 连接 fatal: ${event.message}');
        TopNotification.showError('无法连接服务器，请检查网络设置');
        return;
      }

      _log.info('前台恢复: 连接已恢复');

      // ── Step 4: 重新认证 ──
      await _ref.read(authNotifierProvider.notifier).checkAuth();

      // ── Step 5: 检查认证状态并通知用户 ──
      final authStatus = _ref.read(authStatusProvider);
      if (authStatus == AuthStatus.authenticated) {
        _log.info('前台恢复: 认证成功，连接恢复完成');
        TopNotification.showSuccess('连接已恢复');
      } else {
        _log.warning('前台恢复: 认证失败 (状态=$authStatus)');
        TopNotification.showError('身份验证失败，请重新登录');
      }
    } on TimeoutException {
      _log.warning('前台恢复: 等待 connected 超时(15s)');
      TopNotification.showError('无法恢复连接，请检查网络设置');
    } catch (e, st) {
      _log.error('前台恢复异常: $e', error: e, stackTrace: st);
      TopNotification.showError('连接恢复失败，请稍后重试');
    } finally {
      _isRecovering = false;
    }
  }

  /// 释放资源（Riverpod dispose 时自动调用）。
  void dispose() {
    _log.info('ConnectionGuardService 已释放');
  }
}
