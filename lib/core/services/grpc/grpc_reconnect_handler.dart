import 'dart:async';
import 'dart:isolate';

import '../../constants/api_methods.dart';
import '../../utils/nebula_logger.dart';
import 'buffered_request.dart';
import 'grpc_error_code.dart';
import 'grpc_isolate_command.dart';
import 'grpc_response.dart';
import 'pending_pool.dart';
import 'reconnect_strategy.dart';

/// gRPC 重连编排器。
///
/// 从 [GrpcConnection] 拆分出的重连策略组，负责退避调度、Isolate 重建、
/// 缓冲队列排空。不管理连接状态标志位——由 engine 在调用前后自行维护。
class GrpcReconnectHandler {
  final NebulaLogger _log;

  final ReconnectStrategy _strategy;
  final PendingPool _pool;
  final List<BufferedRequest> _sendBuffer;

  // Engine 的可变状态引用（通过 update 方法同步）
  Isolate? _isolate;
  SendPort? _isolateSendPort;
  final String? Function() _getToken;
  String? _host;
  int _port;

  Timer? _reconnectTimer;

  GrpcReconnectHandler({
    required this._log,
    required this._strategy,
    required this._pool,
    required this._sendBuffer,
    required this._isolate,
    required this._isolateSendPort,
    required this._getToken,
    required this._host,
    required this._port,
  }) {
    // D-06: 网络恢复时取消退避 Timer + 立即重连
    _strategy.onNetworkRecovered = _onNetworkRecovered;
  }

  // ── 状态同步（Engine 在变更后调用） ──

  void updateIsolate(Isolate? isolate, SendPort? sendPort) {
    _isolate = isolate;
    _isolateSendPort = sendPort;
  }

  void updateHost(String? host, int port) {
    _host = host;
    _port = port;
  }

  // ── 重连入口 ──

  /// 执行重连操作（不修改连接状态和连接状态广播，
  /// 由调用方 [GrpcConnection.forceReconnect] 统一管理）。
  void forceReconnect() {
    cancelReconnect();
    _strategy.reset();
    _pool.drain('连接已重置，请重试');
    drainBuffer('连接重置');
    _log.info('forceReconnect: 排空 pending，发起重连');
    _reconnect();
  }

  /// 按退避策略调度下一次重连。
  void scheduleReconnect() {
    if (_reconnectTimer != null) {
      _log.info('重连定时器已在运行，跳过');
      return;
    }
    if (_isolate == null || _isolateSendPort == null) {
      _log.warning('isolate 已销毁，跳过重连');
      return;
    }

    final delay = _strategy.scheduleDelay();
    if (delay < 0) {
      // D-10: 退避预算耗尽，启动 1min 轮询 Timer 检测窗口重置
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
    _log.info('重连定时器已取消');
  }

  /// 用户主动操作触发的重连：立即发起，**不重置退避预算**。
  ///
  /// 与 [scheduleReconnect] 的区别：
  /// - 0 延迟立即发起（不走退避 timer）；
  /// - **不调** `ReconnectStrategy.reset()`，保留 `consecutiveFailures` /
  ///   `_timestamps`，使 `isBlocked`（连续 10 次 fatal / 每小时 10 次）
  ///   熔断保护不被绕过（修复 F1：原 `send()` 断连分支调 `reset()` 清零计数
  ///   导致退避预算被反复重置）；
  /// - 显式调 `ReconnectStrategy.onAttempt()` 计数（`_reconnect()` 自身不调），
  ///   与自动 timer 重连的计数语义一致。
  ///
  /// 若已达 `isBlocked` 阈值仍尝试一次（用户主动给一次机会），
  /// 但绝不刷新预算。probing 态的重复 `ConnectCommand` 由 [GrpcIsolate] 守卫忽略。
  void userPokeReconnect() {
    cancelReconnect();
    if (_isolate == null || _isolateSendPort == null) {
      _log.warning('userPokeReconnect: isolate 未就绪，跳过');
      return;
    }
    _strategy.onAttempt();
    _reconnect();
  }

  // ── D-10: 预算恢复轮询 ──

  Timer? _budgetRecoveryTimer;

  /// 退避预算耗尽时启动 1min 轮询，检测窗口是否重置。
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

  /// 取消重连并重置策略（供 dispose 路径调用）。
  void cancelAndReset() {
    cancelReconnect();
    _strategy.cancelGrace();
  }

  // ── 缓冲管理 ──

  /// 排空引擎侧缓冲队列：连接断开/销毁时调用。
  void drainBuffer(String message) {
    if (_sendBuffer.isEmpty) return;
    _log.info('drainSendBuffer: 排空 ${_sendBuffer.length} 个缓冲请求: $message');
    while (_sendBuffer.isNotEmpty) {
      final req = _sendBuffer.removeAt(0);
      if (!req.completer.isCompleted) {
        req.completer.complete(
          GrpcResponse(code: GrpcErrorCode.connectionReset, message: message),
        );
      }
    }
  }

  // ── 私有 ──

  /// 网络恢复回调（由 ReconnectStrategy 的 connectivity_plus 监听触发）。
  /// D-06: 取消当前退避 Timer，立即发起重连（不走退避）。
  void _onNetworkRecovered() {
    _log.info('网络已恢复，取消退避定时器，立即重连');
    cancelReconnect();
    _reconnect();
  }

  /// 复用现有 isolate 重建 gRPC 连接：仅发新 ConnectCommand，
  /// 由 GrpcIsolate._connect() 清理旧 ClientChannel 并重建双向流。
  void _reconnect() {
    if (_isolate == null || _isolateSendPort == null) {
      _log.warning('_reconnect: isolate 已销毁，跳过');
      return;
    }
    final metadata = <String, String>{};
    final token = _getToken();
    if (token != null && token.isNotEmpty) {
      metadata[ApiMethods.authorizationHeader] = token;
    }
    _log.info('发送 ConnectCommand: host=$_host, port=$_port');
    _isolateSendPort!.send(
      ConnectCommand(host: _host!, port: _port, metadata: metadata),
    );
  }
}
