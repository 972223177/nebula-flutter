import 'dart:async';
import 'dart:isolate';

import '../../constants/api_methods.dart';
import '../../utils/nebula_logger.dart';
import 'grpc_isolate_command.dart';
import 'reconnect_strategy.dart';

/// Connection 状态快照（供 handler 实时读取，消除值拷贝不同步的 F5 问题）。
class ConnectionSnapshot {
  final Isolate? isolate;
  final SendPort? isolateSendPort;
  final String? host;
  final int port;
  final String? token;
  const ConnectionSnapshot({
    this.isolate,
    this.isolateSendPort,
    this.host,
    required this.port,
    this.token,
  });
}

/// gRPC 重连编排器。
///
/// 从 [GrpcConnection] 拆分出的重连策略组，负责退避调度、Isolate 重建。
/// 通过 [ConnectionSnapshot] 函数实时读取 connection 状态，消除值拷贝不同步。
class GrpcReconnectHandler {
  final NebulaLogger _log;
  final ReconnectStrategy _strategy;
  final ConnectionSnapshot Function() _getSnapshot;

  Timer? _reconnectTimer;
  Timer? _budgetRecoveryTimer;

  GrpcReconnectHandler({
    required NebulaLogger log,
    required ReconnectStrategy strategy,
    required ConnectionSnapshot Function() getSnapshot,
  })  : _log = log,
        _strategy = strategy,
        _getSnapshot = getSnapshot {
    _strategy.onNetworkRecovered = _onNetworkRecovered;
  }

  // ── 重连入口 ──

  /// 强制重连：reset 退避预算 + 立即重连（供全新会话/host 切换）。
  void forceReconnect() {
    cancelReconnect();
    _strategy.reset();
    _reconnect();
  }

  /// 按退避策略调度下一次重连。
  void scheduleReconnect() {
    if (_reconnectTimer != null) return;
    final snap = _getSnapshot();
    if (snap.isolate == null || snap.isolateSendPort == null) return;

    final delay = _strategy.scheduleDelay();
    if (delay < 0) {
      _startBudgetRecoveryPolling();
      return;
    }

    _reconnectTimer = Timer(Duration(seconds: delay), () {
      _reconnectTimer = null;
      _strategy.onAttempt();
      _reconnect();
    });
  }

  void cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stopBudgetRecoveryPolling();
  }

  /// 用户主动操作触发的重连：立即发起，**不重置退避预算**。
  void userPokeReconnect() {
    cancelReconnect();
    final snap = _getSnapshot();
    if (snap.isolate == null || snap.isolateSendPort == null) {
      _log.warning('userPokeReconnect: isolate 未就绪，跳过');
      return;
    }
    _strategy.onAttempt();
    _reconnect();
  }

  /// 取消重连并重置策略（供 dispose 路径调用）。
  void cancelAndReset() {
    cancelReconnect();
    _strategy.cancelGrace();
  }

  // ── 预算恢复轮询 ──

  void _startBudgetRecoveryPolling() {
    if (_budgetRecoveryTimer != null) return;
    _log.info('退避预算耗尽，启动 1min 轮询检测窗口重置');
    _budgetRecoveryTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) {
        if (!_strategy.isBlocked) {
          _log.info('退避预算已恢复（窗口重置），自动调度重连');
          _stopBudgetRecoveryPolling();
          _strategy.reset();
          _reconnect();
        }
      },
    );
  }

  void _stopBudgetRecoveryPolling() {
    _budgetRecoveryTimer?.cancel();
    _budgetRecoveryTimer = null;
  }

  // ── 私有 ──

  void _onNetworkRecovered() {
    _log.info('网络已恢复，取消退避定时器，立即重连');
    cancelReconnect();
    _reconnect();
  }

  void _reconnect() {
    final snap = _getSnapshot();
    if (snap.isolate == null || snap.isolateSendPort == null) {
      _log.warning('_reconnect: isolate 已销毁，跳过');
      return;
    }
    final metadata = <String, String>{};
    if (snap.token != null && snap.token!.isNotEmpty) {
      metadata[ApiMethods.authorizationHeader] = snap.token!;
    }
    _log.info('发送 ConnectCommand: host=${snap.host}, port=${snap.port}');
    snap.isolateSendPort!.send(
      ConnectCommand(host: snap.host!, port: snap.port, metadata: metadata),
    );
  }
}
