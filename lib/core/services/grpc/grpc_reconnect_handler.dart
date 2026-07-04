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
/// 从 [GrpcEngine] 拆分出的重连策略组，负责退避调度、Isolate 重建、
/// 缓冲队列排空。不管理 `_connected` 标志位——由 engine 在调用前后自行维护。
class GrpcReconnectHandler {
  final NebulaLogger _log;

  final ReconnectStrategy _strategy;
  final PendingPool _pool;
  final List<BufferedRequest> _sendBuffer;

  // Engine 的可变状态引用（通过 update 方法同步）
  Isolate? _isolate;
  SendPort? _isolateSendPort;
  String? _token;
  String? _host;
  int _port;

  Timer? _reconnectTimer;

  GrpcReconnectHandler({
    required NebulaLogger log,
    required ReconnectStrategy strategy,
    required PendingPool pool,
    required List<BufferedRequest> sendBuffer,
    required Isolate? isolate,
    required SendPort? isolateSendPort,
    required String? token,
    required String? host,
    required int port,
  }) : _log = log,
       _strategy = strategy,
       _pool = pool,
       _sendBuffer = sendBuffer,
       _isolate = isolate,
       _isolateSendPort = isolateSendPort,
       _token = token,
       _host = host,
       _port = port;

  // ── 状态同步（Engine 在变更后调用） ──

  void updateIsolate(Isolate? isolate, SendPort? sendPort) {
    _isolate = isolate;
    _isolateSendPort = sendPort;
  }

  void updateToken(String? token) => _token = token;

  void updateHost(String? host, int port) {
    _host = host;
    _port = port;
  }

  // ── 重连入口 ──

  /// 执行重连操作（不修改 `_connected` 和连接状态广播，
  /// 由调用方 [GrpcEngine.forceReconnect] 统一管理）。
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
    if (delay < 0) return; // 被限流或熔断

    _reconnectTimer = Timer(Duration(seconds: delay), () {
      _reconnectTimer = null;
      _strategy.onAttempt();
      _reconnect();
    });
  }

  void cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _log.info('重连定时器已取消');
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
    _log.info(
      'drainSendBuffer: 排空 ${_sendBuffer.length} 个缓冲请求: $message',
    );
    while (_sendBuffer.isNotEmpty) {
      final req = _sendBuffer.removeAt(0);
      if (!req.completer.isCompleted) {
        req.completer.complete(
          GrpcResponse(
            code: GrpcErrorCode.connectionReset,
            message: message,
          ),
        );
      }
    }
  }

  // ── 私有 ──

  /// 复用现有 isolate 重建 gRPC 连接：仅发新 ConnectCommand，
  /// 由 GrpcIsolate._connect() 清理旧 ClientChannel 并重建双向流。
  void _reconnect() {
    if (_isolate == null || _isolateSendPort == null) {
      _log.warning('_reconnect: isolate 已销毁，跳过');
      return;
    }
    final metadata = <String, String>{};
    if (_token != null && _token!.isNotEmpty) {
      metadata[ApiMethods.authorizationHeader] = _token!;
    }
    _log.info('发送 ConnectCommand: host=$_host, port=$_port');
    _isolateSendPort!.send(
      ConnectCommand(host: _host!, port: _port, metadata: metadata),
    );
  }
}
