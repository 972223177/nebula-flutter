import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/auth/providers/auth_provider.dart';
import 'connection_provider.dart';
import '../../constants/auth_status.dart';
import '../../utils/nebula_logger.dart';
import '../../widgets/top_notification.dart';
import 'app_lifecycle_notifier.dart';
import 'connection_event.dart';
import 'connection_health_monitor.dart';
import 'connection_health_provider.dart';

/// [ConnectionGuardService] 的 Riverpod Provider（Phase 22-03 重构版）。
///
/// 依赖：
/// - `ref.watch(connectionHealthMonitorProvider)` 注入底层 monitor
///   （**不是** `lib/core/providers/connection_guard_provider.dart`——本 Provider 内联在此 service 文件，
///   与 `connectionHealthMonitorProvider` 同目录惯例）。
///
/// 在 `main.dart` 中通过 eager-read 启动，跟随 [ProviderContainer] 生命周期。
/// Provider 名字保留 `connectionGuardProvider` 以最小化 UI 端迁移（D-09 / D-10 决策）。
final connectionGuardProvider = Provider<ConnectionGuardService>((ref) {
  final monitor = ref.watch(connectionHealthMonitorProvider);
  final service = ConnectionGuardService(ref, monitor);
  ref.onDispose(() => service.dispose());
  return service;
});

/// 应用层 UI 通知门脸 + AppLifecycle 探活触发器（Phase 22-03 D-04 / D-07 / D-08）。
///
/// ## 职责（重构后）
/// - 订阅 [connectionHealthMonitorProvider.events] 流，转换 [ConnectionEvent] → [TopNotification]
/// - 监听 [AppLifecycleNotifier] 前台恢复事件：触发 `connection.sendImmediately()` / `connection.forceReconnect()`
/// - 401/403 认证守卫（FailedAuth 事件 → 通知用户重新登录）
///
/// ## 已移交给 ConnectionHealthMonitor 的职责
/// - ❌ 重连状态机（connect/重连 attempt 计数 / failure 处理）（D-04）
/// - ❌ 业务心跳调度（30~60s jitter PING，已迁入 monitor 内部 D-02）
/// - ❌ 等 connected/fatal(15s) timeout 等待模式（monitor 心跳驱动状态变化）
/// - ❌ 防重入 guard（monitor 内部状态机保证时序）
///
/// ## 设计铁律
/// - 不缓存请求：断连期间的请求按现有机制正常失败返回 error，
///   重连后由 `ReconnectCompensationService` 自动补偿数据
/// - 不修改 [GrpcConnection] / [GrpcCodec]：本服务完全使用现有公开 API
/// - 单向依赖：依赖 `connectionHealthMonitorProvider`（D-09 单向依赖约束）
class ConnectionGuardService {
  static final _log = const NebulaLogger('ConnectionGuard');

  final Ref _ref;
  final ConnectionHealthMonitor _monitor;

  /// 订阅 monitor.events 的句柄（[dispose] 中取消）。
  StreamSubscription<ConnectionEvent>? _eventSub;

  /// 前台恢复防重入时间戳：1s 内不重复触发 forceReconnect / sendImmediately。
  ///
  /// Phase 22-03 重构时，重连/探活职责移交给 [ConnectionHealthMonitor]，但 AppLifecycle
  /// 触发的"主动刺激"仍由本类负责。重构后删除原防重入逻辑导致快速前后台切换重复
  /// 触发——这里重新加回"前后连接状态相同 + 1s 内"防重入。
  DateTime? _lastForegroundAt;
  bool? _lastConnectionState;

  ConnectionGuardService(this._ref, this._monitor) {
    _subscribeLifecycle();
    _subscribeMonitorEvents();
    _log.info('ConnectionGuardService 已创建并订阅 monitor.events');
  }

  /// 订阅 [AppLifecycleNotifier]，前台恢复时触发探活/重连。
  void _subscribeLifecycle() {
    _ref.listen<AppLifecycleState?>(appLifecycleNotifierProvider, (prev, next) {
      if (prev == AppLifecycleState.paused && next == AppLifecycleState.resumed) {
        _handleForeground();
      }
    });
  }

  /// 订阅 [ConnectionHealthMonitor.events]，按事件类型映射 [TopNotification]。
  void _subscribeMonitorEvents() {
    _eventSub = _monitor.events.listen(_handleMonitorEvent);
  }

  /// 前台恢复处理（L3：信任但不假设）。
  ///
  /// 重连/等待 connected/fatal(15s) timeout 等重连状态机已移交给
  /// [ConnectionHealthMonitor] 内部（heartbeat + 自动重连状态机驱动）。
  /// 本方法仅负责：
  /// 1. 已连接 → 主动 PING 探活（让 monitor 刷新 latency + lastHeartbeat）
  /// 2. 未连接 → 触发 `connection.forceReconnect()` 作为重连刺激
  /// 3. 重新校验 auth（连接活 ≠ token 有效）
  Future<void> _handleForeground() async {
    final connection = _ref.read(grpcConnectionProvider);
    final now = DateTime.now();

    // 防重入：仅当"前后连接状态相同 + 1s 内"才 skip 触发。
    // - 防重入测试：连续两次 disconnected → skip 第二次（count=1）
    // - 已连接后间隔断连：connected → emitDisconnected → disconnected（状态变化）→ 触发第二次（count=1）
    if (_lastForegroundAt != null &&
        _lastConnectionState != null &&
        _lastConnectionState == connection.isConnected &&
        now.difference(_lastForegroundAt!) < const Duration(seconds: 1)) {
      _log.debug('前台恢复: 防重入（连接状态=${connection.isConnected} 1s 内），跳过');
      return;
    }
    _lastForegroundAt = now;
    _lastConnectionState = connection.isConnected;

    if (connection.isConnected) {
      _log.info('前台恢复: 已连接，启动 PING 探活');
      // 探活包由 ConnectionHealthMonitor._setupPongListener 接收并计算 RTT。
      // 此处不等待 PONG：monitor.events 会异步通知 Connected/Recovered，
      // TopNotification 由 _handleMonitorEvent 统一处理，避免 race。
      // Phase 26 D-XX 迁移：原 sendImmediately('system/ping') 不续 Presence TTL
      // （参见 heartbeat_service.dart KDoc），改走 Direction.PING 通道——
      // 与 HeartbeatService 复用同一 PONG 监听，附带续 TTL 副作用。
      connection.sendPing(
        requestId: 'fg-ping-${now.millisecondsSinceEpoch}',
      );
    } else {
      _log.info('前台恢复: 未连接，触发 forceReconnect');
      connection.forceReconnect();
    }

    // auth 重新校验（连接活 ≠ token 有效）
    await _ref.read(authNotifierProvider.notifier).checkAuth();
    final authStatus = _ref.read(authStatusProvider);
    if (authStatus != AuthStatus.authenticated) {
      _log.warning('前台恢复: 认证失败 (状态=$authStatus)');
      TopNotification.showError('身份验证失败，请重新登录');
    }
  }

  /// [ConnectionEvent] → [TopNotification] 映射。
  ///
  /// 仅用户感知级事件触发通知；过渡事件（Connecting / AuthInProgress /
  /// HandshakeProbing / InGracePeriod）静默通过，由其他事件驱动 UI。
  void _handleMonitorEvent(ConnectionEvent event) {
    switch (event) {
      case Disconnected(:final reason):
        TopNotification.showError(_messageForDisconnect(reason));
      case Failed(:final message):
        TopNotification.showError('连接失败：$message');
      case FailedNetwork(:final detail):
        TopNotification.showError('网络异常：$detail');
      case FailedAuth():
        TopNotification.showError('身份验证失败，请重新登录');
      case Reconnecting():
        TopNotification.showInfo('重连中…');
      case Recovered():
        TopNotification.showSuccess('连接已恢复');
      case BudgetExceeded():
        TopNotification.showError('连接已停止重连（重试 ${event.hourlyRetryCount}，原因：${event.reason} 次/小时，原因：${event.reason}），请稍后重试');
      case Connecting():
      case Connected():
      case AuthInProgress():
      case AuthDone():
      case HandshakeProbing():
      case InGracePeriod():
        // 过渡事件 / 隐式恢复事件 — 不主动通知用户（避免 banner 闪烁）
        break;
    }
  }

  /// [DisconnectReason] → 用户可读文案。
  String _messageForDisconnect(DisconnectReason reason) {
    switch (reason) {
      case DisconnectReason.networkLost:
        return '网络断开';
      case DisconnectReason.userInitiated:
        return '已断开连接';
      case DisconnectReason.serverClosed:
        return '服务器已关闭连接';
      case DisconnectReason.timeout:
        return '连接超时';
    }
  }

  /// 释放资源（Riverpod dispose 时自动调用）。
  Future<void> dispose() async {
    await _eventSub?.cancel();
    _eventSub = null;
    _log.info('ConnectionGuardService 已释放');
  }
}
