import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:grpc/grpc.dart';

import 'package:nebula_flutter/generated/nebula/envelope.pb.dart';
import '../../utils/nebula_logger.dart';
import 'grpc_isolate_command.dart';
import 'grpc_isolate_event.dart';

/// gRPC Isolate 入口函数。
void grpcIsolateMain(SendPort mainSendPort) {
  GrpcIsolate._(mainSendPort)._start();
}

/// 在独立线程中运行 gRPC 双向流。
class GrpcIsolate {
  static final _log = NebulaLogger('GrpcIsolate');
  static const int _protocolVersion = 1;
  static const int _minPingSeconds = 30;
  static const int _maxPingSeconds = 60;

  final SendPort _mainSendPort;
  final ReceivePort _commandPort = ReceivePort();
  final Random _random = Random();

  ClientChannel? _channel;
  ClientCall<List<int>, List<int>>? _call;
  StreamController<List<int>>? _requestController;
  StreamSubscription<List<int>>? _responseSubscription;
  Timer? _pingTimer;
  bool _disposed = false;

  GrpcIsolate._(this._mainSendPort);

  void _start() {
    _mainSendPort.send(_commandPort.sendPort);
    _commandPort.listen(_onCommand);
  }

  void _onCommand(dynamic message) {
    if (_disposed) return;
    switch (message) {
      case ConnectCommand c:
        _connect(c);
      case SendBytesCommand c:
        _sendBytes(c);
      case DisconnectCommand _:
        _disconnect();
    }
  }

  void _emit(IsolateEvent event) {
    if (!_disposed) _mainSendPort.send(event);
  }

  // ──────── 连接 ────────

  Future<void> _connect(ConnectCommand cmd) async {
    try {
      _emit(const ConnectionStateEvent(type: 'connecting'));

      // 清理旧 gRPC 资源（重连场景）：新 ConnectCommand 到来时复用 isolate，
      // 但 channel/call/订阅/心跳 timer 都属于上一次连接，需要先释放
      _stopPingTimer();
      await _responseSubscription?.cancel();
      _responseSubscription = null;
      await _requestController?.close();
      _requestController = null;
      try {
        _call?.cancel();
      } catch (_) {/* call 已结束 */}
      _call = null;
      try {
        await _channel?.shutdown();
      } catch (_) {/* channel 已关闭 */}
      _channel = null;

      _channel = ClientChannel(
        cmd.host,
        port: cmd.port,
        options: ChannelOptions(
          credentials: ChannelCredentials.insecure(),
          keepAlive: ClientKeepAliveOptions(
            pingInterval: const Duration(seconds: 30),
            timeout: const Duration(seconds: 10),
            permitWithoutCalls: true,
          ),
        ),
      );

      _requestController = StreamController<List<int>>.broadcast();

      final method = ClientMethod<List<int>, List<int>>(
        '/nebula.chat.ChatService/chat',
        (msg) => msg,
        (data) => data,
      );

      _call = _channel!.createCall(
        method,
        _requestController!.stream,
        CallOptions(metadata: cmd.metadata),
      );

      _responseSubscription = _call!.response.listen(
        _onResponse,
        onError: _onError,
        onDone: _onDone,
        cancelOnError: false,
      );

      _startPingTimer();
      _emit(const ConnectionStateEvent(type: 'connected'));
      _log.info('gRPC 已连接: ${cmd.host}:${cmd.port}');
    } catch (e) {
      _log.error('连接失败: $e', error: e);
      _emit(ConnectionStateEvent(type: 'error', message: '$e'));
    }
  }

  // ──────── 发送 ────────

  void _sendBytes(SendBytesCommand cmd) {
    if (_call == null || _call!.isCancelled || _disposed) {
      _emit(ErrorEvent('连接未就绪', requestId: cmd.requestId));
      return;
    }
    _requestController?.add(cmd.data);
  }

  // ──────── 接收 ────────

  void _onResponse(List<int> data) {
    try {
      final env = Envelope.fromBuffer(data);

      if (env.direction == Direction.RESPONSE) {
        _emit(ResponseBytesEvent(
          requestId: env.requestId,
          data: data,
        ));
      } else if (env.direction == Direction.PUSH) {
        if (env.hasMessage()) {
          final msg = env.message;
          _emit(PushBytesEvent(
            eventType: msg.eventType.value,
            data: data,
          ));
        }
      } else if (env.direction == Direction.PONG) {
        _emit(const PongEvent());
      } else if (env.direction == Direction.PING) {
        _sendPong();
      }
    } catch (e) {
      _log.error('解析 Envelope 失败: $e', error: e);
    }
  }

  void _onError(Object error) {
    _log.error('流错误: $error', error: error);
    _emit(ConnectionStateEvent(type: 'error', message: '$error'));
    _stopPingTimer();
  }

  void _onDone() {
    _log.warning('流已关闭');
    _emit(const ConnectionStateEvent(type: 'disconnected'));
    _stopPingTimer();
  }

  // ──────── 心跳 ────────

  void _startPingTimer() {
    _pingTimer?.cancel();
    _scheduleNextPing();
  }

  void _scheduleNextPing() {
    if (_disposed) return;
    final seconds = _minPingSeconds + _random.nextInt(_maxPingSeconds - _minPingSeconds + 1);
    _pingTimer = Timer(Duration(seconds: seconds), () {
      _sendPing();
      _scheduleNextPing();
    });
  }

  void _sendPing() {
    if (_call == null || _call!.isCancelled || _disposed) return;
    final env = Envelope(
      direction: Direction.PING,
      protocolVersion: _protocolVersion,
    );
    _requestController?.add(env.writeToBuffer());
  }

  void _sendPong() {
    if (_call == null || _call!.isCancelled || _disposed) return;
    final env = Envelope(
      direction: Direction.PONG,
      protocolVersion: _protocolVersion,
    );
    _requestController?.add(env.writeToBuffer());
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  // ──────── 断开 ────────

  void _disconnect() {
    _disposed = true;
    _stopPingTimer();
    _responseSubscription?.cancel();
    _requestController?.close();
    _call?.cancel();
    _channel?.shutdown();
    _commandPort.close();
  }
}
