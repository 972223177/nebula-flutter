import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/app_lifecycle_notifier.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';

/// 连接守卫服务（Phase 27 / 重构）。
///
/// 职责：监听 App 前台生命周期，从后台恢复时做一次连接探活 / 触发重连，并刷新鉴权态。
///
/// 注意：连接状态与鉴权失败的**用户提示**已统一收敛到 `ConnectionStatusPill`
/// （监听 `connectionEventProvider` 与 `connectionAuthEventProvider`），本服务
/// 不再弹出任何 `TopNotification` toast —— 否则会出现多个通知叠加（如退出登录时
/// 连接断开事件连续触发多条 toast）。
final connectionGuardProvider = Provider<ConnectionGuardService>((ref) {
  final service = ConnectionGuardService(ref);
  ref.onDispose(() => service.dispose());
  return service;
});

class ConnectionGuardService {
  static final _log = const NebulaLogger('ConnectionGuard');

  final Ref _ref;
  Timer? _foregroundDebounce;

  ConnectionGuardService(this._ref) {
    _subscribeLifecycle();
    _log.info('ConnectionGuardService 已创建（连接/鉴权提示统一交由 ConnectionStatusPill）');
  }

  void _subscribeLifecycle() {
    _ref.listen<AppLifecycleState?>(appLifecycleNotifierProvider, (prev, next) {
      if (prev == AppLifecycleState.paused &&
          next == AppLifecycleState.resumed) {
        _handleForeground();
      }
    });
  }

  void _handleForeground() {
    _foregroundDebounce?.cancel();
    _foregroundDebounce = Timer(const Duration(milliseconds: 500), _doForegroundAction);
  }

  Future<void> _doForegroundAction() async {
    final connection = _ref.read(grpcConnectionProvider);
    final now = DateTime.now();

    if (connection.isConnected) {
      _log.info('前台恢复: 已连接，启动 PING 探活');
      connection.sendPing(requestId: 'fg-ping-${now.millisecondsSinceEpoch}');
    } else {
      _log.info('前台恢复: 未连接，触发 forceReconnect');
      connection.forceReconnect(reason: ReconnectReason.recovery);
    }

    // 刷新鉴权态。鉴权失败的提示（FailedAuth）已由 ConnectionStatusPill 统一呈现，
    // 此处不弹 toast，避免与方块叠加。
    await _ref.read(authNotifierProvider.notifier).checkAuth();
  }

  Future<void> dispose() async {
    _foregroundDebounce?.cancel();
    _log.info('ConnectionGuardService 已释放');
  }
}
