import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';

/// 业务心跳服务（Phase 26 D-03/D-04 抽取）。
///
/// 从 `ConnectionHealthMonitor` 抽取的心跳调度逻辑，独立类以便单元测试
/// （GRPC-HEALTH-05 SC4）+ 配置化（D-04）+ 复用性。
///
/// ## 设计要点
///
/// - **两层心跳**（D-01/D-02 + D-05）：
///   - Transport keepalive：HTTP/2 PING 帧，由 `GrpcIsolate._createChannel`
///     的 `ChannelOptions.keepAlive` 配置（**固定 30s**，无 jitter）。
///   - Application heartbeat：本服务负责，`Direction.PING` envelope
///     （经 `GrpcConnection.sendPing` 绕过 Dispatcher，**30~60s jitter**），
///     服务端收到会续保 Presence TTL（避免静默过期）。
///
/// - **回调通知**：本服务只负责心跳调度 + RTT 计算 + 超时检测，
///   health 字段更新与 fatal 重连通过回调通知 [ConnectionHealthMonitor]：
///   - [onPongReceived] → Monitor.recordLatency + recordHeartbeat
///   - [onPongTimeout] → Monitor 调用 `connection.markHeartbeatFailure`
///
/// - **PONG 订阅**（D-03）：本服务构造时订阅 `connection.onPongEvent`，
///   dispose 时取消。Monitor 不再直接订阅 PONG 事件。
///
/// ## 调用时机
///
/// - [start]：`ConnectionHealthMonitor` 收到 `ConnectionStateType.connected` 时
/// - [stop]：`disconnected` / `error` / `fatal` 时
/// - [dispose]：Riverpod Provider 销毁时（`ref.onDispose`）
class HeartbeatService {
  static final _log = const NebulaLogger('HeartbeatService');

  final GrpcConnection _connection;

  /// 心跳最小间隔（默认 30s）。可注入用于测试。
  final Duration minInterval;

  /// 心跳最大间隔（默认 60s，弱网时）。可注入用于测试。
  final Duration maxInterval;

  /// PONG 超时阈值（默认 8s，与现有 D-16 一致）。
  final Duration pongTimeout;

  /// 注入 Random 供测试确定性验证 jitter 间隔。生产用 `Random()`。
  @visibleForTesting
  final Random random;

  /// PONG 到达回调，参数为 RTT 延迟。Monitor 用此更新 health.latency / lastHeartbeat。
  final void Function(Duration rtt)? onPongReceived;

  /// PONG 超时回调，参数为强类型 HeartbeatFailure。Monitor 用此触发
  /// `connection.markHeartbeatFailure(failure)` 走 fatal 重连路径。
  final void Function(HeartbeatFailure failure)? onPongTimeout;

  Timer? _heartbeatTimer;
  Timer? _pongTimeoutTimer;
  StreamSubscription<void>? _pongSub;
  DateTime? _lastPingAt;
  int _consecutiveMisses = 0;

  HeartbeatService(
    this._connection, {
    this.minInterval = ConnectionConfig.heartbeatMin,
    this.maxInterval = ConnectionConfig.heartbeatMax,
    this.pongTimeout = ConnectionConfig.pongTimeout,
    Random? random,
    this.onPongReceived,
    this.onPongTimeout,
  }) : random = random ?? Random() {
    _setupPongListener();
  }

  // ════════════════════════════════════════════════════════════════
  // 公开 API
  // ════════════════════════════════════════════════════════════════

  /// 启动心跳周期（幂等：已有 timer 先取消）。
  ///
  /// jitter = `minInterval.inSeconds + random.nextInt(maxInterval - minInterval + 1)`。
  /// 使用 Timer（非 periodic）：`_sendPing` 内部会显式 reschedule，
  /// 避免 periodic 在取消/重启时与停止逻辑耦合。
  void start() {
    _heartbeatTimer?.cancel();
    final span = maxInterval.inSeconds - minInterval.inSeconds + 1;
    final seconds =
        minInterval.inSeconds + (span > 0 ? random.nextInt(span) : 0);
    _heartbeatTimer = Timer(Duration(seconds: seconds), _sendPing);
    _log.debug('start: 调度 ${seconds}s 后首次 PING');
  }

  /// 停止心跳：取消所有 timer + 清空 `_lastPingAt`。
  void stop() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = null;
    _lastPingAt = null;
  }

  /// PONG 到达处理（由 `onPongEvent` 订阅回调）。
  ///
  /// `onPongEvent` 是 `Stream<void>`（不带时间戳），所以本方法无参。
  ///
  /// 流程：
  /// 1. 防御：`_lastPingAt == null` → 静默忽略（可能收到非探活 PONG）
  /// 2. 计算 RTT = `now - _lastPingAt`
  /// 3. 取消 PONG 超时 Timer + 重置连续超时计数
  /// 4. 触发 `onPongReceived(rtt)` 回调
  void handlePong() {
    final sentAt = _lastPingAt;
    if (sentAt == null) {
      _log.debug('handlePong: _lastPingAt==null, 忽略非探活 PONG');
      return;
    }
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = null;
    _consecutiveMisses = 0;
    final rtt = DateTime.now().difference(sentAt);
    _lastPingAt = null;
    _log.debug('handlePong: rtt=$rtt');
    onPongReceived?.call(rtt);
  }

  /// 释放资源：取消 PONG 订阅 + 所有 Timer + 清空状态。
  ///
  /// 由 Riverpod Provider 销毁时调用（`ref.onDispose(service.dispose)`）。
  /// 多次调用幂等。
  Future<void> dispose() async {
    stop();
    await _pongSub?.cancel();
    _pongSub = null;
    _consecutiveMisses = 0;
    _log.info('HeartbeatService 已释放');
  }

  // ════════════════════════════════════════════════════════════════
  // 私有
  // ════════════════════════════════════════════════════════════════

  /// 心跳 tick 回调（Timer 触发）：发 PING + 锚定 `_lastPingAt` + 启动 PONG 超时 Timer。
  void _sendPing() {
    _lastPingAt = DateTime.now();
    // 通过 GrpcConnection.sendPing 走 Direction.PING 通道（Phase 26 D-XX 协议切换）：
    // - 经 [GrpcIsolate._sendApplicationPing] 直接写
    //   `Envelope(direction: Direction.PING, requestId)`，不经 Dispatcher；
    // - 服务端会续 Presence TTL（保证"在线"状态）；
    // - 失败静默（_isolateSendPort 为空时跳过），避免打断上层调度。
    _connection.sendPing(
      requestId: 'ping-${_lastPingAt!.millisecondsSinceEpoch}',
    );
    // 启动 PONG 超时 Timer（D-16）：pongTimeout 内未收 PONG -> markHeartbeatFailure
    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = Timer(pongTimeout, _onPongTimeout);
    _log.debug('_sendPing: at=$_lastPingAt, PONG 超时 Timer 已启动 (${pongTimeout.inSeconds}s)');
    // 调度下一轮（_sendPing 不自动 reschedule）
    start();
  }

  /// PONG 超时回调（D-16）。
  ///
  /// 检查 `_lastPingAt` 非空（即确实在等待 PONG），若非空触发
  /// `onPongTimeout` 回调（Monitor 调用 `connection.markHeartbeatFailure`
  /// 走 fatal 重连路径），然后停止心跳等待重连。
  void _onPongTimeout() {
    _pongTimeoutTimer = null;
    if (_lastPingAt == null) return; // 已被 handlePong 清空（迟到 Timer）
    _consecutiveMisses++;
    final sentAt = _lastPingAt;
    _lastPingAt = null;
    _log.warning(
      '_onPongTimeout: PONG 超时 (sentAt=$sentAt, '
      'consecutiveMisses=$_consecutiveMisses)',
    );
    onPongTimeout?.call(const PongTimeoutHeartbeatFailure());
    // 停止心跳周期，等待重连后 Monitor.start() 重新启动
    stop();
  }

  /// 订阅 `connection.onPongEvent`，将 PONG 转发到 [handlePong]。
  ///
  /// 构造时调用一次，订阅句柄存在 `_pongSub` 字段，[dispose] 中取消。
  void _setupPongListener() {
    _pongSub = _connection.onPongEvent.listen((_) => handlePong());
    _log.debug('_setupPongListener: 已订阅 connection.onPongEvent');
  }
}
