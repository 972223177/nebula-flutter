import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/app_lifecycle_notifier.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';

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

  /// 前台探活 PONG 等待窗口（docs/grpc-reconnect-pending.md §4.2 方案 B）。
  ///
  /// 超时判定连接半死（PING 石沉大海且 L1 无感知）→ forceReconnect。
  /// 测试可经 `connectionGuardProvider.overrideWith` 注入短窗口。
  final Duration probeTimeout;

  // ── 探活会话（同一时刻至多一个，见 [_probeConnection]）──
  Completer<void>? _probePong;
  Timer? _probeTimer;
  StreamSubscription<void>? _probeSub;
  bool _disposed = false;

  ConnectionGuardService(
    this._ref, {
    this.probeTimeout = const Duration(seconds: 5),
  }) {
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
      _log.info(
        '前台恢复: 已连接，启动 PING 探活（等 PONG ${probeTimeout.inSeconds}s）',
      );
      // fire-and-forget：探活结果独立判定（超时才重连），不阻塞下方 checkAuth。
      _probeConnection(
        connection,
        requestId: 'fg-ping-${now.millisecondsSinceEpoch}',
      );
    } else {
      _log.info('前台恢复: 未连接，触发 forceReconnect');
      connection.forceReconnect(reason: ReconnectReason.recovery);
    }

    // 刷新鉴权态。鉴权失败的提示（FailedAuth）已由 ConnectionStatusPill 统一呈现，
    // 此处不弹 toast，避免与方块叠加。不被探活等待阻塞——保持原有即时刷新时序。
    await _ref.read(authPortProvider).checkAuth();
  }

  /// L3 前台探活判定（§4.2 方案 B）：PING 后等 PONG，超时判定连接半死 → 重连。
  ///
  /// 背景：后台 OS 静默杀 socket 时，`isConnected` 可能保持陈旧的 true，且
  /// 半死流（socket buffer 吞写入、无 FIN/RST）连 L1 都无感知——此前 PING
  /// 只是 fire-and-forget，无任何结果判定，首个业务请求要挂满 30s timeout。
  ///
  /// 语义要点：
  /// - **先订阅 PONG 再发 PING**（避免快 PONG 竞态漏收）；
  /// - `onPongEvent` 是 `Stream<void>`（无 requestId 归属），**任何一颗 PONG
  ///   都证明流活着**——心跳 PONG 顶替探活 PONG 可接受；
  /// - 超时后先查 [GrpcConnection.isConnected]：探活期间 L1 可能已感知断开
  ///   并进入重连流程，避免二次 forceReconnect（L1 竞态短路）；
  /// - 重连走既有 `forceReconnect(recovery)` → 5 步补偿链，无新路径。
  Future<void> _probeConnection(
    GrpcConnection connection, {
    required String requestId,
  }) async {
    final pong = _probePong = Completer<void>();
    _probeSub = connection.onPongEvent.listen((_) {
      if (!pong.isCompleted) pong.complete();
    });
    _probeTimer = Timer(probeTimeout, () {
      if (!pong.isCompleted) {
        pong.completeError(
          TimeoutException('前台探活 PONG 超时(${probeTimeout.inSeconds}s)'),
        );
      }
    });
    try {
      connection.sendPing(requestId: requestId);
      await pong.future;
      _log.info('前台探活: PONG 正常，连接存活');
    } on TimeoutException {
      if (_disposed || !connection.isConnected) {
        _log.info('前台探活超时，但连接已被 L1 断开处理或服务已释放，跳过重连');
        return;
      }
      _log.warning('前台探活超时，判定连接半死，强制重连');
      connection.forceReconnect(reason: ReconnectReason.recovery);
    } finally {
      _probeTimer?.cancel();
      _probeTimer = null;
      await _probeSub?.cancel();
      _probeSub = null;
      _probePong = null;
    }
  }

  Future<void> dispose() async {
    _foregroundDebounce?.cancel();
    _disposed = true;
    // 唤醒挂起的探活（若有）：走 TimeoutException 分支后按 _disposed 短路，
    // 避免异步函数永久悬挂在 pong.future 上。
    if (!(_probePong?.isCompleted ?? true)) {
      _probePong!.completeError(TimeoutException('ConnectionGuard disposed'));
    }
    _probeTimer?.cancel();
    await _probeSub?.cancel();
    _log.info('ConnectionGuardService 已释放');
  }
}
