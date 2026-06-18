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
  StreamSubscription? _channelConnectionSub;
  Timer? _pingTimer;
  /// 握手 PING 超时定时器：_connect() 发出握手 PING 后启动，
  /// 在 [_handshakeTimeout] 内未收到 PONG 则判定连接失败。
  /// 替代旧的固定 200ms 启发式延迟——连接确认的延迟 = 1 个 RTT（典型 < 1ms），
  /// 不依赖任何拍脑袋的固定常量。
  Timer? _handshakeTimeoutTimer;
  static const Duration _handshakeTimeout = Duration(seconds: 5);
  bool _handshakeDone = false;
  /// 握手 PING 待发标志：true 表示 _connect() 已完成 createCall 但尚未发送握手 PING，
  /// 等待 ClientChannel.onConnectionStateChanged 触发 ready 后再发送。
  /// 修复 broadcast StreamController 在无订阅者时静默丢弃事件的根因。
  bool _handshakePending = false;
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
      _log.info('========== 连接流程开始 ==========');
      _log.info('目标地址: ${cmd.host}:${cmd.port}');
      _log.info('gRPC 方法路径: /nebula.chat.ChatService/chat');
      _log.info('Metadata 数量: ${cmd.metadata.length} (authorization=${cmd.metadata.containsKey("authorization") ? "已设置" : "未设置"})');
      _emit(const ConnectionStateEvent(type: 'connecting'));

      // 重置握手待发标志：进入新连接流程时立即清零，
      // 防止旧 channel 的 onConnectionStateChanged 'ready' 回调在切换瞬间误触新连接的握手 PING
      _handshakePending = false;

      // 清理旧 gRPC 资源（重连场景）：新 ConnectCommand 到来时复用 isolate，
      // 但 channel/call/订阅/心跳 timer 都属于上一次连接，需要先释放
      _log.info('清理旧资源: pingTimer=${_pingTimer != null}, subscription=${_responseSubscription != null}, channelSub=${_channelConnectionSub != null}, call=${_call != null}');
      _stopPingTimer();
      await _channelConnectionSub?.cancel();
      _channelConnectionSub = null;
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

      _log.info('创建 ClientChannel: ${cmd.host}:${cmd.port}');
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

      _log.info('调用 createCall 创建双向流');
      _call = _channel!.createCall(
        method,
        _requestController!.stream,
        CallOptions(metadata: cmd.metadata),
      );
      _log.info('createCall 返回: call=$_call, isCancelled=${_call!.isCancelled}');

      // 监听 ClientChannel 的 HTTP/2 传输层状态（gRPC Dart 库内部）
      // 这能告诉我们：HTTP/2 PREFACE/SETTINGS 协商是否完成（ready）、
      // TCP 是否失败（transientFailure）、连接何时被关闭（shutdown）。
      // ready 事件同时用作发送握手 PING 的触发器：此时 gRPC 库已经订阅
      // _requestController.stream，向其 add() 不再会被 broadcast 默默丢弃。
      _log.info('订阅 ClientChannel.onConnectionStateChanged（HTTP/2 传输层）');
      _channelConnectionSub = _channel!.onConnectionStateChanged.listen(
        (state) {
          final stateName = state.name;
          _log.info('========== [HTTP/2 传输层] ClientChannel 状态变化: $stateName ==========');
          switch (stateName) {
            case 'connecting':
              _log.info('  含义: 正在建立 HTTP/2 连接（TCP 握手 + PREFACE + SETTINGS）');
            case 'ready':
              _log.info('  含义: HTTP/2 连接就绪，可以收发 DATA 帧');
              _log.info('  含义: 此时 gRPC 库应该消费 _requestController.stream 并把 PING envelope 写到 socket');
              // HTTP/2 ready 后再发握手 PING：此时 gRPC 库已订阅 request stream，
              // add() 不会被 broadcast StreamController 静默丢弃
              if (_handshakePending) {
                _handshakePending = false;
                _log.info('HTTP/2 已 ready 且 _requestController 订阅者就绪，现在发送握手 PING');
                _sendHandshakePing();
              }
            case 'transientFailure':
              _log.info('  含义: 临时失败（如 TCP 失败、超时），gRPC 库会自动重试');
            case 'idle':
              _log.info('  含义: 当前无活动 RPC');
            case 'shutdown':
              _log.info('  含义: 连接已关闭');
          }
        },
        onError: (Object e) => _log.error('ClientChannel.onConnectionStateChanged 错误: $e', error: e),
      );

      _log.info('订阅 _call.response 流（onResponse/onError/onDone）');
      _responseSubscription = _call!.response.listen(
        _onResponse,
        onError: _onError,
        onDone: _onDone,
        cancelOnError: false,
      );

      // 隐式连接确认：发一个握手 PING，等服务端回 PONG 后才 emit 'connected'。
      // 这避开了 Dart gRPC ClientChannel 惰性连接导致 createCall 立即成功的陷阱——
      // 真正的 EPERM/UNAVAILABLE 会在 PING 发不出去或 PONG 超时时显现。
      //
      // 时序修复：不立即发握手 PING，而是设置 _handshakePending = true，
      // 等到 onConnectionStateChanged 触发 'ready' 状态后再发。
      // 原因：_requestController 是 broadcast StreamController，在没有订阅者时
      // add() 会静默丢弃事件；而 gRPC 库内部订阅 stream 发生在 HTTP/2 ready 之后。
      // 立即发 PING 会落入"无订阅者"的窗口期被默默丢弃，导致 5s 后握手超时。
      _handshakeDone = false;
      _log.info('createCall 完成，等待 HTTP/2 ready 后再发握手 PING');
      _handshakePending = true;
      // 注意：不在此处启动握手超时定时器。超时由 _sendHandshakePing() 在
      // HTTP/2 ready 真正发出 PING 后启动，避免"还没发就倒数"的语义错误。
      // 若 ready 事件 5s 内未触发，_onHandshakeTimeout 由 _connect() 启动的
      // 兜底定时器处理（见下方）。
      _handshakeTimeoutTimer?.cancel();
      _handshakeTimeoutTimer = Timer(_handshakeTimeout, _onHandshakeTimeout);
      _log.info('========== 连接流程初始化完成（等待 ready + PONG） ==========');
    } catch (e, st) {
      _log.error('连接失败: $e', error: e, stackTrace: st);
      _log.error('失败时状态: channel=${_channel != null}, call=${_call != null}, requestController=${_requestController != null}');
      _emit(ConnectionStateEvent(type: 'error', message: '$e'));
    }
  }

  void _sendHandshakePing() {
    if (_disposed || _call == null || _call!.isCancelled) {
      _log.warning('握手 PING 取消发送: disposed=$_disposed, call==null=${_call == null}, isCancelled=${_call?.isCancelled}');
      return;
    }
    final env = Envelope(
      direction: Direction.PING,
      protocolVersion: _protocolVersion,
    );
    final bytes = env.writeToBuffer();
    _log.info('========== 发送握手 PING ==========');
    _log.info('Envelope 内容: direction=${env.direction.name} (值=${env.direction.value}), protocolVersion=${env.protocolVersion}, requestId="${env.requestId}"');
    _log.info('字节长度: ${bytes.length} bytes');
    _log.info('Hex: ${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}');
    // 诊断：写入前确认订阅者状态。修复前因 gRPC 库尚未订阅 stream，
    // broadcast controller 的 add() 会静默丢弃，导致 PING 永远到不了 socket。
    _log.info('[_handshake] add() 诊断: hasListener=${_requestController?.hasListener}, isClosed=${_requestController?.isClosed}');
    _requestController?.add(bytes);
    _log.info('已写入 _requestController，等待 gRPC 库消费并通过 HTTP/2 发到 socket');
    // 真正发出 PING 后，重置超时定时器（从 ready 回调触发时才会计时）
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = Timer(_handshakeTimeout, _onHandshakeTimeout);
  }

  void _onHandshakeTimeout() {
    _handshakeTimeoutTimer = null;
    if (_disposed || _handshakeDone) return;
    _log.error('========== 握手超时（${_handshakeTimeout.inSeconds}s 未收到 PONG）==========');
    _log.error('当前状态: call.isCancelled=${_call?.isCancelled}, requestController.isClosed=${_requestController?.isClosed}');
    // _log.error('诊断:');
    // _log.error('  1) PING envelope 已构造并写入 _requestController（见上面的 Hex）');
    // _log.error('  2) gRPC Dart 库是否消费了 _requestController.stream 并写入 HTTP/2 stream？');
    // _log.error('  3) HTTP/2 SETTINGS/PREFACE 协商是否完成？');
    // _log.error('  4) 服务端是否注册了 nebula.chat.ChatService/chat 方法？');
    // _log.error('  5) 防火墙/proxy 是否拦截了 HTTP/2 stream？');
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
      _log.info('========== 收到 _call.response 数据（${data.length} bytes）==========');
      _log.info('Hex: ${data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}');
      final env = Envelope.fromBuffer(data);
      _log.info('反序列化成功: direction=${env.direction.name} (值=${env.direction.value}), requestId="${env.requestId}", protocolVersion=${env.protocolVersion}');

      if (env.direction == Direction.RESPONSE) {
        // 收到任何业务响应 = transport 双向流通；
        // 严格意义上要等服务端响应一个 RPC 才算业务层握手完成。
        // 实战中：PING/PONG 握手独立运行，这里仅透传响应。
        _log.info('→ 透传 RESPONSE 到主 Isolate (requestId=${env.requestId})');
        _emit(ResponseBytesEvent(
          requestId: env.requestId,
          data: data,
        ));
      } else if (env.direction == Direction.PUSH) {
        if (env.hasMessage()) {
          final msg = env.message;
          _log.info('→ 收到 PUSH 事件 (eventType=${msg.eventType.name}, 值=${msg.eventType.value})');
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
          _log.info('========== gRPC 握手成功（收到 PONG）==========');
          // 握手成功后启动业务层心跳定时器
          _startPingTimer();
        } else {
          _log.info('收到 PONG（业务层心跳）');
        }
        _emit(const PongEvent());
      } else if (env.direction == Direction.PING) {
        _log.info('→ 收到服务端 PING（不回 PONG 会导致服务端 90s 后断开），立即回 PONG');
        _sendPong();
      } else {
        _log.warning('未知 Direction: ${env.direction.name} (值=${env.direction.value})');
      }
    } catch (e, st) {
      _log.error('解析 Envelope 失败: $e', error: e, stackTrace: st);
      _log.error('原始字节 Hex: ${data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}');
    }
  }

  void _onError(Object error) {
    // 握手未完成时收到错误 → 整个 connect 流程失败
    if (!_handshakeDone) {
      _cancelHandshakeTimeout();
      _log.error('========== 握手阶段流错误 ==========');
      _log.error('错误类型: ${error.runtimeType}');
      _log.error('错误内容: $error');
      _log.error('含义: gRPC 库已经判定 HTTP/2 stream 不可用（TCP 失败 / 协议错误 / 服务端拒绝）');
      _emit(ConnectionStateEvent(type: 'error', message: '$error'));
      return;
    }
    // 握手后运行时断连
    _handshakeDone = false;
    _log.error('========== 运行时流错误 ==========');
    _log.error('错误类型: ${error.runtimeType}');
    _log.error('错误内容: $error');
    _emit(ConnectionStateEvent(type: 'error', message: '$error'));
    _stopPingTimer();
  }

  void _onDone() {
    _log.warning('========== 流已关闭（onDone）==========');
    _log.warning('含义: gRPC 库主动关闭了 _call.response 流（可能是服务端 COMPLETE/RST/网络中断）');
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
    _log.info('下次业务层 PING 将在 ${seconds}s 后');
    _pingTimer = Timer(Duration(seconds: seconds), () {
      _sendPing();
      _scheduleNextPing();
    });
  }

  void _sendPing() {
    if (_call == null || _call!.isCancelled || _disposed) {
      _log.warning('业务层 PING 取消发送: call==null=${_call == null}, isCancelled=${_call?.isCancelled}, disposed=$_disposed');
      return;
    }
    final env = Envelope(
      direction: Direction.PING,
      protocolVersion: _protocolVersion,
    );
    final bytes = env.writeToBuffer();
    _log.info('发送业务层 PING (${bytes.length} bytes)');
    _requestController?.add(bytes);
  }

  void _sendPong() {
    if (_call == null || _call!.isCancelled || _disposed) {
      _log.warning('PONG 取消发送: call==null=${_call == null}, isCancelled=${_call?.isCancelled}, disposed=$_disposed');
      return;
    }
    final env = Envelope(
      direction: Direction.PONG,
      protocolVersion: _protocolVersion,
    );
    final bytes = env.writeToBuffer();
    _log.info('回 PONG 给服务端 (${bytes.length} bytes)');
    _requestController?.add(bytes);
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
    _channelConnectionSub?.cancel();
    _channelConnectionSub = null;
    _responseSubscription?.cancel();
    _requestController?.close();
    _call?.cancel();
    _channel?.shutdown();
    _commandPort.close();
  }
}
