import 'dart:async';
import 'dart:isolate';

import 'package:nebula_flutter/generated/nebula/envelope.pb.dart';

import '../../utils/nebula_logger.dart';

import 'grpc_isolate.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';
import 'grpc_response.dart';

/// gRPC 引擎单例。
/// 管理 GrpcIsolate 生命周期、请求-响应匹配、推送分发、重连。
class GrpcEngine {
  static final _log = NebulaLogger('GrpcEngine');

  String? _host;
  int _port = 9090;
  String? _token;
  bool _connected = false;

  Isolate? _isolate;
  SendPort? _isolateSendPort;
  ReceivePort? _isolateReceivePort;

  final Map<String, Completer<GrpcResponse>> _pendingRequests = {};
  int _requestIdCounter = 0;

  final Map<int, StreamController<List<int>>> _subscribers = {};

  int _retryCount = 0;
  Timer? _reconnectTimer;
  static const int _maxRetriesPerHour = 10;
  final List<DateTime> _retryTimestamps = [];

  Timer? _gracePeriodTimer;
  static const Duration _gracePeriod = Duration(seconds: 60);
  bool _inGracePeriod = false;

  static const int _protocolVersion = 1;

  final StreamController<bool> _connectionStateController =
      StreamController.broadcast();
  Stream<bool> get onConnectionStateChanged => _connectionStateController.stream;
  bool get isConnected => _connected;

  void configure({required String host, int port = 9090, String? token}) {
    _host = host;
    _port = port;
    _token = token;
  }

  Future<void> connect() async {
    if (_host == null) throw StateError('GrpcEngine 未配置 host');
    await _startIsolate();
  }

  /// 发送请求并返回 GrpcResponse。
  Future<GrpcResponse> send(
    String method,
    List<int> requestBytes, [
    Map<String, String> metadata = const {},
  ]) async {
    final requestId = _generateRequestId();
    final completer = Completer<GrpcResponse>();
    _pendingRequests[requestId] = completer;

    final timeout = Timer(const Duration(seconds: 30), () {
      if (!completer.isCompleted) {
        _pendingRequests.remove(requestId);
        completer.complete(GrpcResponse(code: 1005, message: '请求超时: $method'));
      }
    });
    completer.future.whenComplete(() => timeout.cancel());

    // 组装 Envelope
    final envelope = Envelope(
      direction: Direction.REQUEST,
      requestId: requestId,
      protocolVersion: _protocolVersion,
      request: Request(method: method, params: requestBytes, metadata: metadata.entries),
    );

    _isolateSendPort?.send(
      SendBytesCommand(requestId: requestId, data: envelope.writeToBuffer()),
    );

    return completer.future;
  }

  /// 订阅推送事件。
  Stream<List<int>> subscribe(int eventType) {
    if (!_subscribers.containsKey(eventType)) {
      _subscribers[eventType] = StreamController<List<int>>.broadcast();
    }
    return _subscribers[eventType]!.stream;
  }

  Future<void> disconnect() async {
    _cancelReconnect();
    _cancelGracePeriod();
    _isolateSendPort?.send(const DisconnectCommand());
    await _cleanupIsolate();
    _connected = false;
    _connectionStateController.add(false);
  }

  // ──────── Isolate 管理 ────────

  Future<void> _startIsolate() async {
    try {
      _isolateReceivePort = ReceivePort();
      _isolate = await Isolate.spawn(
        grpcIsolateMain,
        _isolateReceivePort!.sendPort,
      );

      _isolateSendPort = await _isolateReceivePort!.first as SendPort;
      _isolateReceivePort!.listen(_onIsolateEvent);

      final metadata = <String, String>{};
      if (_token != null) metadata['authorization'] = _token!;

      _isolateSendPort!.send(ConnectCommand(
        host: _host!,
        port: _port,
        metadata: metadata,
      ));
    } catch (e) {
      _log.error('启动 GrpcIsolate 失败: $e', error: e);
      _connected = false;
      _connectionStateController.add(false);
      _scheduleReconnect();
    }
  }

  void _onIsolateEvent(dynamic event) {
    switch (event) {
      case ResponseBytesEvent e:
        _handleResponse(e);
      case PushBytesEvent e:
        _handlePush(e);
      case PongEvent _:
        break;
      case ConnectionStateEvent e:
        _handleConnectionState(e);
      case ErrorEvent e:
        _log.error('GrpcIsolate 错误: ${e.message}');
        if (e.requestId != null) {
          _pendingRequests[e.requestId]
              ?.complete(GrpcResponse(code: 1005, message: e.message));
          _pendingRequests.remove(e.requestId);
        }
    }
  }

  void _handleResponse(ResponseBytesEvent event) {
    final completer = _pendingRequests.remove(event.requestId);
    if (completer != null && !completer.isCompleted) {
      try {
        final envelope = Envelope.fromBuffer(event.data);
        final resp = envelope.response;
        completer.complete(GrpcResponse(
          code: resp.code,
          message: resp.msg,
          resultBytes: resp.result.isEmpty ? null : resp.result,
        ));
      } catch (e) {
        completer.complete(GrpcResponse(code: 1005, message: '响应解析失败'));
      }
    }
  }

  void _handlePush(PushBytesEvent event) {
    final controller = _subscribers[event.eventType];
    if (controller != null && !controller.isClosed) {
      controller.add(event.data);
    }
  }

  void _handleConnectionState(ConnectionStateEvent event) {
    switch (event.type) {
      case 'connected':
        _connected = true;
        _retryCount = 0;
        _retryTimestamps.clear();
        _cancelGracePeriod();
        _connectionStateController.add(true);
      case 'disconnected':
      case 'error':
        _connected = false;
        _connectionStateController.add(false);
        if (!_inGracePeriod) {
          _startGracePeriod();
        } else {
          _scheduleReconnect();
        }
    }
  }

  // ──────── 重连 ────────

  void _scheduleReconnect() {
    if (_reconnectTimer != null) return;
    final now = DateTime.now();
    _retryTimestamps.removeWhere((ts) => now.difference(ts).inMinutes >= 60);
    if (_retryTimestamps.length >= _maxRetriesPerHour) return;

    final delay = Duration(seconds: _backoff(_retryCount));
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      _retryCount++;
      _retryTimestamps.add(DateTime.now());
      _cleanupIsolate().then((_) => _startIsolate());
    });
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  int _backoff(int n) => (1 << n).clamp(1, 30);

  void _startGracePeriod() {
    _inGracePeriod = true;
    _gracePeriodTimer = Timer(_gracePeriod, () {
      _inGracePeriod = false;
      if (!_connected) _scheduleReconnect();
    });
  }

  void _cancelGracePeriod() {
    _gracePeriodTimer?.cancel();
    _gracePeriodTimer = null;
    _inGracePeriod = false;
  }

  Future<void> _cleanupIsolate() async {
    _isolateSendPort = null;
    if (_isolateReceivePort != null) {
      _isolateReceivePort!.close();
    }
    _isolateReceivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    for (final entry in _pendingRequests.entries) {
      if (!entry.value.isCompleted) {
        entry.value.complete(GrpcResponse(code: 1005, message: '连接已断开'));
      }
    }
    _pendingRequests.clear();
  }

  String _generateRequestId() {
    _requestIdCounter++;
    return 'eng_${DateTime.now().millisecondsSinceEpoch}_$_requestIdCounter';
  }

  void dispose() {
    unawaited(disconnect());
    for (final c in _subscribers.values) {
      unawaited(c.close());
    }
    _subscribers.clear();
    unawaited(_connectionStateController.close());
  }
}
