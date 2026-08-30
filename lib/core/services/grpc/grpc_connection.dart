import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event_bus.dart';
import 'package:nebula_flutter/core/services/grpc/connection_target.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_command.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_reconnect_handler.dart';
import 'package:nebula_flutter/core/services/grpc/isolate_lifecycle.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_strategy.dart';

/// 重连意图：决定 [GrpcConnection.forceReconnect] 是否复位连接生命周期。
///
/// - [recovery]：断连恢复（GOAWAY / 前台恢复 / 手动重试 / 自动退避）—— 连接成功后
///   视为"断连恢复"，触发离线补偿。
/// - [hardReset]：硬重置（switchHost / 登出吊销）—— 随后的连接视为"首次连接"，
///   不触发离线补偿（无离线窗口，避免跨 host 串数据 / 登出后无谓重同步）。
enum ReconnectReason { recovery, hardReset }

/// 连接生命周期 phase（原独立 ConnectionLifecycle 子组件，已合并回 facade）。
///
/// - [initial]：从未建立过连接
/// - [connected]：当前 channel 已 up
/// - [dropped]：曾连上后掉线
///
/// 仅承载连接 phase 转移（无副作用）；副作用（广播 onConnectionEvent、
/// 派发 ReconnectSuccessEvent、启动宽限期）由 facade 在调用转移方法后编排。
enum LifecyclePhase {
  initial,
  connected,
  dropped,
}

/// gRPC 连接层门面（facade / 编排者）。
///
/// 经过拆分后，本类只负责**编排**，底层职责下沉到独立子组件：
/// - [ConnectionTarget]    配置（host/port/默认解析）
/// - [IsolateLifecycle]    isolate 生命周期（spawn / 握手 / 清理）
/// - [ConnectionEventBus]  事件总线（7 个 typed 流 + 入站事件路由）
/// - [ReconnectStrategy] / [GrpcReconnectHandler] 重连（已独立）
///
/// 连接 phase 状态机（[LifecyclePhase]）体量薄、方法本质是 facade 编排步骤，
/// 合并回本类而非独立子组件——避免薄包装 + 跨文件跳转，且无独立单测覆盖。
///
/// 所有对外 getter / 方法签名与拆分前 1:1 一致，外部调用方（grpc_caller /
/// connection_health_monitor / connection_guard_service / 各 debug 页 / 测试）
/// 零改动。
class GrpcConnection {
  static final _log = const NebulaLogger('GrpcConnection');

  /// 单次请求最大字节数（5 MB），防止恶意或异常大请求撑爆内存。
  static const int _maxRequestBytes = 5 * 1024 * 1024;

  /// method 名称格式校验：允许 `模块/方法` 或 `模块/子模块/方法`（支持 camelCase）。
  /// 二级路径（如 MCP 对齐后的 `external/tools/list`）合法，故用 `+/...` 至少一层。
  static final RegExp _methodPattern = RegExp(r'^[a-zA-Z_]+(/[a-zA-Z_]+)+$');

  // ════════════════════════════════════════════════════
  // 子组件 + 字段
  // ════════════════════════════════════════════════════

  /// 连接生命周期 phase（合并自原 ConnectionLifecycle 子组件）。
  LifecyclePhase _phase = LifecyclePhase.initial;

  /// 最近一次断连原因快照（`error` / `disconnected` / `fatal` 事件的
  /// `type + message`），供重连审计日志串联因果。仅诊断用途，不参与状态机判定。
  String? _lastDisconnectReason;

  final ConnectionTarget _target = ConnectionTarget();
  final ConnectionEventBus _bus = ConnectionEventBus();
  late final IsolateLifecycle _isolate = IsolateLifecycle(log: _log.info);
  late final ReconnectStrategy _strategy = ReconnectStrategy();
  late final GrpcReconnectHandler _reconnectHandler = GrpcReconnectHandler(
    log: _log,
    strategy: _strategy,
    // 注意：快照直接读子组件的底层值（与拆分前读取 _isolate / _isolateSendPort /
    // _host / _port 私有字段一致），**不**走 facade 的公开 getter —— 后者可能被
    // 测试 Fake 重写，导致重连快照误判 isolate 就绪而走远。
    getSnapshot: () => ConnectionSnapshot(
      isolate: _isolate.isolate,
      isolateSendPort: _isolate.sendPort,
      host: _target.host,
      port: _target.port,
      disconnectReason: _lastDisconnectReason,
    ),
  );

  // ════════════════════════════════════════════════════
  // 构造
  // ════════════════════════════════════════════════════

  /// 构造 [GrpcConnection]。
  ///
  /// Connection 层不持有 token：鉴权粒度是 per-request（token 经各业务请求的
  /// Envelope.Request.metadata 携带，由 GrpcCaller 实时拉取），建连（ConnectCommand）
  /// 的 metadata 不含 token，故 Connection 无需 token 读取回调。
  GrpcConnection() {
    _isolate.events.listen(_onIsolateMessage);
  }

  // ════════════════════════════════════════════════════
  // 公开 API
  // ════════════════════════════════════════════════════

  /// 公开事件流（委托 EventBus）。
  Stream<ConnectionStateEvent> get onConnectionEvent => _bus.onConnectionEvent;
  Stream<void> get onPongEvent => _bus.onPongEvent;
  Stream<bool> get onConnectionStateChanged => _bus.onConnectionStateChanged;
  Stream<ReconnectSuccessEvent> get onReconnectSuccess =>
      _bus.onReconnectSuccess;
  Stream<ResponseEvent> get onResponseEvent => _bus.onResponseEvent;
  Stream<DecodedPushEvent> get onDecodedPushEvent => _bus.onDecodedPushEvent;
  Stream<ErrorEvent> get onErrorEvent => _bus.onErrorEvent;

  /// 当前是否处于 connected phase（拉取式快照）。
  ///
  /// 与 [onConnectionEvent] 流描述同一事实：流负责推送变化、本 getter 负责
  /// 查询当前态。外部（grpc_caller / connection_guard_service）据此拉取当前态。
  bool get isConnected => _phase == LifecyclePhase.connected;

  /// 连接状态查询（委托子组件）。
  bool get isReconnectBlocked => _strategy.isBlocked;
  int get currentRetryCount => _strategy.currentRetryCount;
  int get hourlyRetryCount => _strategy.hourlyRetryCount;
  String? get currentHost => _target.host;
  int get currentPort => _target.port;
  ReconnectStrategy get strategy => _strategy;
  GrpcReconnectHandler get reconnectHandler => _reconnectHandler;
  Isolate? get isolate => _isolate.isolate;
  SendPort? get isolateSendPort => _isolate.sendPort;
  GrpcHostResolver get defaultHostResolver => _target.defaultHostResolver;

  /// 配置 host/port。
  void configure({required String host, int port = 9090}) =>
      _target.configure(host: host, port: port);

  /// 用默认解析初始化 host。
  void initHostByDefault() => _target.initHostByDefault();

  /// 切换到新的 host/port 并触发 channel 重建。
  ///
  /// 不销毁 Isolate — 复用现有 Isolate，仅通过 ConnectCommand 让
  /// GrpcIsolate._connect() 清理旧 ClientChannel 并用新 host/port 重建。
  /// Connection 层不含 token（鉴权粒度是 per-request，token 由 GrpcCaller
  /// 在业务请求的 metadata 中实时携带），故 switchHost 仅重建 channel，
  /// 不影响任何业务请求的鉴权 metadata。
  ///
  /// 此为 fire-and-forget 方法：不等待重连结果。
  /// UI 层可通过 [onConnectionEvent] 监听连接状态。
  void switchHost({required String host, int port = 9090}) {
    _log.info('switchHost: $host:$port (旧=$currentHost:$currentPort)');
    configure(host: host, port: port);
    // 硬重置（全新会话）：随后的连接视为"首次连接"，不触发离线补偿。
    forceReconnect(reason: ReconnectReason.hardReset);
  }

  /// 发起 gRPC 连接。
  ///
  /// [waitConnected] 为 true 时阻塞直到 HTTP/2 ready + PONG 完成，
  /// 确保连接就绪后再运行后续鉴权（checkAuth）。
  Future<void> connect({bool waitConnected = false}) async {
    if (currentHost == null) throw StateError('GrpcConnection 未配置 host');
    _strategy.reset();
    _log.info(
      'connect() 启动: host=$currentHost, port=$currentPort, '
      'connected=$isConnected',
    );
    try {
      await _isolate.start(
        host: currentHost!,
        port: currentPort,
      );
    } catch (e) {
      // spawn / 握手 / send 任何一步失败都回退到未连接态，调度重连下次再试。
      _log.error('启动 GrpcIsolate 失败: $e', error: e);
      _markDisconnected();
      _bus.emitConnectionEvent(
        ConnectionStateEvent(type: ConnectionStateType.error, message: '$e'),
      );
      _reconnectHandler.scheduleReconnect();
    }
    if (waitConnected && !isConnected) {
      _log.info('connect() waitConnected: 等待 connected 或致命事件...');
      final event = await onConnectionEvent
          .firstWhere(
            (e) =>
                e.type == ConnectionStateType.connected ||
                e.type == ConnectionStateType.fatal ||
                e.type == ConnectionStateType.error ||
                e.type == ConnectionStateType.disconnected,
          )
          .timeout(const Duration(seconds: 30));
      _log.info('connect() waitConnected: 收到事件 ${event.type.name}');
      if (event.type == ConnectionStateType.connected) {
        _log.info('connect() waitConnected: 完成');
        return;
      }
      // 仅 fatal 视为不可恢复；error/disconnected 由后台重连处理，
      // 继续等待最终 connected，避免首连失败后上层误判为永久失败。
      if (event.type == ConnectionStateType.fatal) {
        final msg = event.message ?? '连接不可恢复';
        _log.warning('connect() waitConnected: fatal — $msg');
        throw NetworkException(msg);
      }
      _log.info(
        'connect() waitConnected: 收到 ${event.type.name}，继续等待 connected',
      );
    }
  }

  /// 主动重建 ClientChannel（不销毁 isolate），委托 [GrpcReconnectHandler] 执行。
  ///
  /// [reason] 声明本次重建的意图，决定重连成功后是否派发 [ReconnectSuccessEvent]
  /// 触发 [ReconnectCompensationService] 离线补偿。
  void forceReconnect({required ReconnectReason reason}) {
    _log.info('forceReconnect(reason=${reason.name})');
    _markDisconnected(); // 广播 false（connected→dropped；initial/dropped 不动）
    if (reason == ReconnectReason.hardReset) {
      // 硬重置：让随后的连接被当作"首次连接"（initial），不触发离线补偿。
      _resetPhaseToInitial();
    }
    _reconnectHandler.forceReconnect();
  }

  /// 通用发送 API（D-15 方案 A）。
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    assert(
      _isolate.sendPort != null,
      'sendImmediately 必须在 _isolateSendPort 非空时调用',
    );
    assert(
      _methodPattern.hasMatch(method),
      'sendImmediately 拒绝非法 method: "$method"',
    );
    assert(
      requestBytes.length <= _maxRequestBytes,
      'sendImmediately 拒绝超大请求: bytes=${requestBytes.length}',
    );
    _isolate.sendPort!.send(
      SendRequestCommand(
        requestId: requestId,
        method: method,
        paramsBytes: requestBytes,
        metadata: metadata,
      ),
    );
  }

  /// 业务心跳探活（Phase 26 D-XX 协议切换）。
  void sendPing({String? requestId}) {
    final port = _isolate.sendPort;
    if (port == null) {
      _log.debug('sendPing: _isolateSendPort 未就绪，跳过');
      return;
    }
    port.send(SendPingCommand(requestId: requestId));
  }

  /// 心跳失败标记 API（D-16）— Plan-4 引入 [HeartbeatFailure] 异常后,
  /// Monitor 检测到 PONG 超时调用本方法触发 fatal 重连路径。
  ///
  /// 注意：此处**仅**广播 fatal [ConnectionStateEvent] 到 [onConnectionEvent]，
  /// 不调用 [_handleConnectionState]（保持与原实现一致：心跳失败对生命周期的影响
  /// 由上层通过 [onConnectionEvent] 间接驱动）。
  void markHeartbeatFailure(HeartbeatFailure failure) {
    _log.warning(
      'markHeartbeatFailure: ${failure.message} (code=${failure.code})',
    );
    _bus.emitConnectionEvent(
      ConnectionStateEvent(
        type: ConnectionStateType.fatal,
        message: failure.message,
      ),
    );
  }

  /// 测试钩子：允许测试从外部注入一个 Isolate 句柄。
  @visibleForTesting
  set testIsolate(Isolate? value) => _isolate.setTestIsolate(value);

  /// 测试钩子：允许测试从外部触发连接状态处理。
  @visibleForTesting
  void handleConnectionStateForTest(ConnectionStateEvent event) {
    _handleConnectionState(event);
  }

  /// 销毁连接 + 关闭所有 StreamController。
  Future<void> dispose() async {
    _reconnectHandler.cancelAndReset();
    _strategy.dispose(); // 清理 connectivity_plus 订阅
    _isolate.sendPort?.send(const DisconnectCommand());
    await _isolate.stop();
    _markDisconnected();
    await _bus.close();
  }

  // ════════════════════════════════════════════════════
  // 私有 — 入站事件编排
  // ════════════════════════════════════════════════════

  void _onIsolateMessage(dynamic event) {
    if (event is ConnectionStateEvent) {
      _handleConnectionState(event);
    } else {
      if (event is ErrorEvent) {
        _log.error('GrpcIsolate 错误: ${event.message}');
      }
      _bus.routeRaw(event);
    }
  }

  void _handleConnectionState(ConnectionStateEvent event) {
    final suffix = event.message != null ? ' (msg=$event.message)' : '';
    _log.info('Connection 收到连接状态事件: $event.type.name$suffix');
    _bus.emitConnectionEvent(event);

    switch (event.type) {
      case ConnectionStateType.connecting:
        break; // 仅记日志

      case ConnectionStateType.connected:
        final isRecovery = _markConnected();
        _strategy.onConnected();
        if (isRecovery) {
          _log.info('重连成功（recovery），触发离线补偿');
          _bus.emitReconnectSuccess(
            ReconnectSuccessEvent(reconnectedAt: serverClock.now()),
          );
        }

      case ConnectionStateType.disconnected:
      case ConnectionStateType.error:
        _lastDisconnectReason = '${event.type.name}: ${event.message ?? ''}';
        _log.warning(
          '连接断开/出错: ${event.type.name}, '
          'message=${event.message}, ${_strategy.detail}',
        );
        _markDisconnected();
        if (event.isGoAway) {
          _log.info('GOAWAY 触发的 error，跳过 5s 宽限期，立即 forceReconnect');
          forceReconnect(reason: ReconnectReason.recovery);
        } else if (!_strategy.startGrace(_reconnectHandler.scheduleReconnect)) {
          // 已进入宽限期，等待到期
        }

      case ConnectionStateType.fatal:
        _lastDisconnectReason = '${event.type.name}: ${event.message ?? ''}';
        _log.error('收到 FATAL 事件: ${event.message}');
        _markDisconnected();
    }
  }

  // ════════════════════════════════════════════════════
  // 私有 — 连接生命周期 phase 状态机（合并自原 ConnectionLifecycle）
  // ════════════════════════════════════════════════════

  /// 标记已连接，返回是否「重连恢复」（曾 connected 后 dropped 再 connected）。
  ///
  /// 仅当此前处于 [LifecyclePhase.dropped] 才视为恢复，触发离线补偿。
  bool _markConnected() {
    final isRecovery = _phase == LifecyclePhase.dropped;
    _phase = LifecyclePhase.connected;
    return isRecovery;
  }

  /// 标记断开（connected → dropped）。仅在已连接态有效；
  /// [LifecyclePhase.initial] / [LifecyclePhase.dropped] 下的掉线忽略，避免重复转移。
  void _markDisconnected() {
    if (_phase == LifecyclePhase.connected) {
      _phase = LifecyclePhase.dropped;
    }
  }

  /// 硬重置：复位到初始态（登出 / 切换 host）。
  void _resetPhaseToInitial() {
    _phase = LifecyclePhase.initial;
  }
}
