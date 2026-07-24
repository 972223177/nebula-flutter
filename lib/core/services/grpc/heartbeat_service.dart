import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../errors/heartbeat_failure.dart';
import '../../utils/nebula_logger.dart';
import 'grpc_connection.dart';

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
///   - Application heartbeat：本服务负责，[Direction.PING] envelope
///     （**30~60s jitter**，经 [GrpcConnection.sendPing]）。
///
/// - **为什么走 Direction.PING 而不是 `system/ping` RPC**：
///   - `Direction.PING` 是 envelope 协议层的控制帧，由 [GrpcIsolate] 直接
///     写双向流，**不经**业务 Dispatcher / AuthInterceptor；
///   - 服务端收到 `Direction.PING` 会**续期 Presence 在线状态 TTL**，
///     保证客户端"在线"状态不静默过期——`system/ping`（Request/Dispatcher）
///     **不会**续 TTL，是个坑；
///   - `system/ping` 留给"建流后未登录的预检"或"服务端诊断"等窄场景。
///   （参见 `envelope.proto` Direction 注释 + Phase 26 决策 D-XX）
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

  /// PONG 超时阈值（默认 12s）。
  ///
  /// 客户端仅等待服务端 PONG 应答；与 `keepAliveTimeout`（服务端 HTTP/2
  /// keepalive 超时，约 10s 量级）解耦——本值管"这次探没回就重连"，与
  /// [minInterval]（管"多久探一次"）独立。
  /// 取值建议 10~15s（Phase 26 D-XX）：太短会在弱网下误杀，太长则延迟
  /// 断开检测。
  final Duration pongTimeout;

  /// 注入 Random 供测试确定性验证 jitter 间隔。生产用 `Random()`。
  @visibleForTesting
  final Random random;

  /// PONG 到达回调，参数为 RTT 延迟。Monitor 用此更新 health.latency / lastHeartbeat。
  void Function(Duration rtt)? onPongReceived;

  /// PONG 超时回调，参数为强类型 HeartbeatFailure。Monitor 用此触发
  /// `connection.markHeartbeatFailure(failure)` 走 fatal 重连路径。
  void Function(HeartbeatFailure failure)? onPongTimeout;

  Timer? _heartbeatTimer;
  Timer? _pongTimeoutTimer;
  StreamSubscription<void>? _pongSub;
  DateTime? _lastPingAt;
  int _consecutiveMisses = 0;

  HeartbeatService(
    this._connection, {
    this.minInterval = const Duration(seconds: 30),
    this.maxInterval = const Duration(seconds: 60),
    this.pongTimeout = const Duration(seconds: 12),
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
  /// jitter = `minInterval + random * (maxInterval - minInterval)`，以毫秒精度
  /// 计算（Phase 26 D-XX 修正：原先用 `inSeconds` 对亚秒级 interval 会截断成 0，
  /// 导致测试场景与"心跳过密"无限触发）。
  /// 使用 Timer（非 periodic）：`_sendPing` 内部会显式 reschedule，
  /// 避免 periodic 在取消/重启时与停止逻辑耦合。
  void start() {
    _heartbeatTimer?.cancel();
    final minMs = minInterval.inMilliseconds;
    final maxMs = maxInterval.inMilliseconds;
    final span = maxMs - minMs + 1;
    final ms = minMs + (span > 0 ? random.nextInt(span) : 0);
    _heartbeatTimer = Timer(Duration(milliseconds: ms), _sendPing);
    _log.debug('start: 调度 ${ms}ms 后首次 PING');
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


  /// Phase 26 D-XX：后置绑定 onPongReceived / onPongTimeout 回调。
  /// 设计动机：[ConnectionHealthMonitor] 通过 [heartbeatServiceFactory]
  /// 注入自定义 HeartbeatService 时，factory 闭包引用 Monitor 会形成循环
  /// 依赖（factory 在 Monitor 构造时同步执行）。本方法允许 Monitor 构造后
  /// 再绑定回调，避免循环。
  void bindCallbacks({
    void Function(Duration rtt)? onPongReceived,
    void Function(HeartbeatFailure failure)? onPongTimeout,
  }) {
    if (onPongReceived != null) this.onPongReceived = onPongReceived;
    if (onPongTimeout != null) this.onPongTimeout = onPongTimeout;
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
  ///
  /// 语义变更（Phase 26 D-XX）：每次 PING **独立启动一个 PONG 超时窗口**，与
  /// 已存在的 PONG timer 并存（**不**取消旧的）。语义类比 TCP keepalive——
  /// 每次探测有自己的超时窗口，第一个超时的探测即视为心跳失败。
  ///
  /// 旧实现每次新 PING 都**重置** PONG timer，会导致 `minInterval < pongTimeout`
  /// 时 PONG 永远来不及触发就被新 PING 取消（也使测试场景不可达）。修复后行为：
  ///
  /// **A. PONG 已到达**（[handlePong]）：
  /// - 清空 `_lastPingAt` + cancel 当前 `_pongTimeoutTimer`（最新 timer）；
  /// - 残留旧 timer 触发时 `_lastPingAt == null` → [_onPongTimeout] early-return；
  ///   ✅ 不会重复触发 fatal。
  ///
  /// **B. PONG 永不到达**（per-probe 失败，user spec "这次探没回就重连"）：
  /// - 每个 PING 的 timer **独立**触发；第一个超时的 timer 走 [_onPongTimeout]，
  ///   触发 `onPongTimeout` → `markHeartbeatFailure` → `stop()`；
  /// - 后续 timer 触发时 `_lastPingAt` 已被 `stop()` 清空 → early-return；
  ///   ✅ 仅 fatal **一次**（不会误判"健康的新 PING"为失败）。
  void _sendPing() {
    _lastPingAt = DateTime.now();
    // 通过 GrpcConnection.sendPing 走 Direction.PING 通道：
    // - 经 [GrpcIsolate._sendApplicationPing] 直接写
    //   `Envelope(direction: Direction.PING, request_id)`，不经 Dispatcher；
    // - 服务端会续 Presence TTL（保证"在线"状态）；
    // - 失败静默（_isolateSendPort 为空时跳过），避免打断上层调度。
    _connection.sendPing(
      requestId: 'ping-${_lastPingAt!.millisecondsSinceEpoch}',
    );
    // 启动 PONG 超时 Timer（D-16）：**独立**窗口，不取消已有 timer
    // （参见本方法 KDoc 关于"每个 PING 独立窗口"的语义说明）
    _pongTimeoutTimer = Timer(pongTimeout, _onPongTimeout);
    _log.debug('_sendPing: at=$_lastPingAt, PONG 超时 Timer 已启动 (${pongTimeout.inMilliseconds}ms)');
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
