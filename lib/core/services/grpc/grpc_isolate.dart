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
  /// 握手 PING 超时定时器：_connect() 发出握手 PING 后启动，
  /// 在 [_handshakeTimeout] 内未收到 PONG 则判定连接失败。
  /// 替代旧的固定 200ms 启发式延迟——连接确认的延迟 = 1 个 RTT（典型 < 1ms），
  /// 不依赖任何拍脑袋的固定常量。
  Timer? _handshakeTimeoutTimer;
  static const Duration _handshakeTimeout = Duration(seconds: 5);
  bool _handshakeDone = false;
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

      // 隐式连接确认：发一个握手 PING，等服务端回 PONG 后才 emit 'connected'。
      // 这避开了 Dart gRPC ClientChannel 惰性连接导致 createCall 立即成功的陷阱——
      // 真正的 EPERM/UNAVAILABLE 会在 PING 发不出去或 PONG 超时时显现。
      _handshakeDone = false;
      _sendHandshakePing();
    } catch (e) {
      _log.error('连接失败: $e', error: e);
      _emit(ConnectionStateEvent(type: 'error', message: '$e'));
    }
  }

  void _sendHandshakePing() {
    if (_disposed || _call == null || _call!.isCancelled) return;
    _log.info('发送握手 PING');
    _sendPing();
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = Timer(_handshakeTimeout, _onHandshakeTimeout);
  }

  void _onHandshakeTimeout() {
    _handshakeTimeoutTimer = null;
    if (_disposed || _handshakeDone) return;
    _log.error('握手超时（${_handshakeTimeout.inSeconds}s 未收到 PONG）');
    _emit(ConnectionStateEvent(type: 'error', message: '握手超时：未收到 PONG'));
  }

  void _cancelHandshakeTimeout() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = null;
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
        // 收到任何业务响应 = transport 双向流通；
        // 严格意义上要等服务端响应一个 RPC 才算业务层握手完成。
        // 实战中：PING/PONG 握手独立运行，这里仅透传响应。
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
        // 收到 PONG = 握手成功
        if (!_handshakeDone) {
          _handshakeDone = true;
          _cancelHandshakeTimeout();
          _emit(const ConnectionStateEvent(type: 'connected'));
          _log.info('gRPC 握手成功（收到 PONG）');
          // 握手成功后启动业务层心跳定时器
          _startPingTimer();
        }
        _emit(const PongEvent());
      } else if (env.direction == Direction.PING) {
        _sendPong();
      }
    } catch (e) {
      _log.error('解析 Envelope 失败: $e', error: e);
    }
  }

  void _onError(Object error) {
    // 握手未完成时收到错误 → 整个 connect 流程失败
    if (!_handshakeDone) {
      _cancelHandshakeTimeout();
      _log.error('握手阶段流错误: $error', error: error);
      _emit(ConnectionStateEvent(type: 'error', message: '$error'));
      return;
    }
    // 握手后运行时断连
    _handshakeDone = false;
    _log.error('流错误: $error', error: error);
    _emit(ConnectionStateEvent(type: 'error', message: '$error'));
    _stopPingTimer();
  }

  void _onDone() {
    _log.warning('流已关闭');
    _cancelHandshakeTimeout();
    _handshakeDone = false;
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
    _cancelHandshakeTimeout();
    _handshakeDone = false;
    _responseSubscription?.cancel();
    _requestController?.close();
    _call?.cancel();
    _channel?.shutdown();
    _commandPort.close();
  }
}
