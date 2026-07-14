// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:math';

import 'package:grpc/grpc.dart';
import 'package:nebula_flutter/generated/nebula/envelope.pb.dart';

import '../server_clock.dart';

/// 应用层心跳 + 握手探测控制器。
///
/// 封装两套独立计时器：
/// 1. **握手探测**：HTTP/2 ready 后发 PING，5s 内未收 PONG 判为探测失败。
/// 2. **业务心跳**：established 态下 30~60s jitter 周期发 PING，
///    业务请求成功发送可重置计时（数据本身就是活性证明）。
///
/// 持有 [_call] / [_requestController] / [_handshakeState] 的引用，
/// 由 [GrpcIsolate] 在创建时注入；状态变更通过 [onProbingFailed] / [onDisconnected]
/// 回调通知宿主做状态机迁移。
class HeartbeatController {
  HeartbeatController({
    required StreamController<List<int>>? Function() getRequestController,
    required ClientCall<List<int>, List<int>>? Function() getCall,
    required bool Function() isDisposed,
    required int protocolVersion,
    Random? random,
  })  : getRequestController = getRequestController,
        getCall = getCall,
        isDisposed = isDisposed,
        protocolVersion = protocolVersion,
        _random = random ?? Random();

  final StreamController<List<int>>? Function() getRequestController;
  final ClientCall<List<int>, List<int>>? Function() getCall;
  final bool Function() isDisposed;
  final int protocolVersion;
  final Random _random;

  // ──────── 握手探测 ────────

  /// HTTP/2 ready 回调中调用：发握手 PING，5s 内未收 PONG 视为探测失败。
  static const Duration _handshakeTimeout = Duration(seconds: 5);
  Timer? _handshakeTimeoutTimer;

  /// 业务心跳（30~60s jitter）。
  static const int _minPingSeconds = 30;
  static const int _maxPingSeconds = 60;
  Timer? _pingTimer;

  /// 本次 Timer 预期触发时间（epoch ms），用于补偿主 isolate 阻塞导致的延迟累积。
  /// 用 serverClock 而非 DateTime.now()，与项目"客户端时钟不可信"铁律一致。
  int? _nextPingExpected;

  // ──────── 状态机回调 ────────

  /// 握手 PING 发出后 5s 未收 PONG 时触发。
  void Function()? onProbingFailed;

  // ──────── 握手控制 ────────

  /// 启动握手超时兜底定时器。
  ///
  /// 调用时机：
  /// - [GrpcIsolate._connect] 末尾（兜底：若 HTTP/2 始终未 ready）
  /// - [HeartbeatController.sendHandshakePing] 真正发包后（重置窗口）
  void startHandshakeTimeout() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = Timer(_handshakeTimeout, _onHandshakeTimeout);
  }

  /// HTTP/2 ready 后调用：发握手 PING。
  ///
  /// 守卫条件：流未销毁 / call 有效 / controller 仍可写。
  /// 成功发包后会 [startHandshakeTimeout] 重置超时窗口。
  bool sendHandshakePing() {
    if (isDisposed()) return false;
    final call = getCall();
    if (call == null || call.isCancelled) return false;
    final ctrl = getRequestController();
    if (ctrl == null || ctrl.isClosed || !ctrl.hasListener) return false;

    ctrl.add(_buildEnvelope(Direction.PING).writeToBuffer());
    startHandshakeTimeout();
    return true;
  }

  void _onHandshakeTimeout() {
    _handshakeTimeoutTimer = null;
    if (isDisposed()) return;
    onProbingFailed?.call();
  }

  void cancelHandshakeTimeout() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = null;
  }

  // ──────── 业务心跳 ────────

  /// established 态进入时调用：启动业务心跳循环。
  void start() {
    _pingTimer?.cancel();
    _scheduleNextPing();
  }

  /// 业务请求成功发送后调用：重置心跳计时，
  /// 让下次主动 PING 延后到 `_minPingSeconds` 之后。
  void reset() {
    _pingTimer?.cancel();
    _scheduleNextPing();
  }

  /// 流错误 / onDone 时调用：停止业务心跳。
  void stop() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  void _scheduleNextPing() {
    if (isDisposed()) return;
    final seconds =
        _minPingSeconds + _random.nextInt(_maxPingSeconds - _minPingSeconds + 1);
    _nextPingExpected = serverClock.nowMs() + seconds * 1000;
    _pingTimer = Timer(Duration(seconds: seconds), _onPingTimer);
  }

  void _onPingTimer() {
    if (isDisposed()) return;
    _sendPing();
    // 补偿 drift：若回调因主 isolate 繁忙而延迟触发，缩短下一跳间隔
    final drift = _nextPingExpected != null
        ? ((serverClock.nowMs() - _nextPingExpected!) / 1000).round()
        : 0;
    final seconds =
        _minPingSeconds + _random.nextInt(_maxPingSeconds - _minPingSeconds + 1);
    final compensated = (seconds - drift).clamp(1, seconds);
    _nextPingExpected = serverClock.nowMs() + compensated * 1000;
    _pingTimer = Timer(Duration(seconds: compensated), _onPingTimer);
  }

  void _sendPing() {
    if (isDisposed()) return;
    final call = getCall();
    if (call == null || call.isCancelled) return;
    final ctrl = getRequestController();
    if (ctrl == null || ctrl.isClosed || !ctrl.hasListener) return;
    ctrl.add(_buildEnvelope(Direction.PING).writeToBuffer());
  }

  /// 收到服务端 PING 时回包。
  void sendPong() {
    if (isDisposed()) return;
    final call = getCall();
    if (call == null || call.isCancelled) return;
    final ctrl = getRequestController();
    if (ctrl == null || ctrl.isClosed || !ctrl.hasListener) return;
    ctrl.add(_buildEnvelope(Direction.PONG).writeToBuffer());
  }

  // ──────── 清理 ────────

  /// 释放所有计时器。`_cleanupConnection` 中调用。
  void dispose() {
    _handshakeTimeoutTimer?.cancel();
    _handshakeTimeoutTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _nextPingExpected = null;
  }

  // ──────── 内部 ────────

  Envelope _buildEnvelope(Direction dir) => Envelope(
        direction: dir,
        protocolVersion: protocolVersion,
      );
}
