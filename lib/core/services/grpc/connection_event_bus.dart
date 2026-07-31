import 'dart:async';

import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// 连接事件总线：持有 typed StreamController 并负责入站事件的路由分发。
///
/// 从 [GrpcConnection] 抽出的独立子组件：
/// - 各 `onXxx` getter 对应 facade 的公开事件流；
/// - [routeRaw] 是 `_onIsolateEvent` switch 的 1:1 迁移，将
///   ResponseEvent / DecodedPushEvent / PongEvent / ErrorEvent 路由到对应 controller
///   （ConnectionStateEvent 不在此路由，由 facade 拦截编排）；
/// - [emitConnectionEvent] / [emitReconnectSuccess] 供 facade 编排时广播；
/// - [onConnectionStateChanged]（bool 流）不单独广播，由 [onConnectionEvent]
///   经 map 派生，故不再有 `emitState`——上游只需 emit 详细事件即可。
///
/// 所有 emit / route 方法内部均守卫 `isClosed`，dispose 后调用安全（不抛错）。
class ConnectionEventBus {
  /// 连接级状态事件流（connecting/connected/disconnected/error/fatal）。
  /// emit: facade 编排时 [emitConnectionEvent]（所有状态变更点统一广播）；
  /// 订阅: [GrpcCaller]（联动 drain/flush）、[ConnectionHealthMonitor]（健康记录）。
  final _connectionEventController =
      StreamController<ConnectionStateEvent>.broadcast();

  /// 心跳 PONG 事件流（void，仅作"收到 PONG"脉冲信号）。
  /// emit: isolate `_onPong` 经 facade [routeRaw] 路由；
  /// 订阅: isolate 侧握手探测 / [ConnectionHealthMonitor] 心跳超时判定。
  final _pongEventController = StreamController<void>.broadcast();

  /// 重连成功事件流（触发离线补偿 / 待发请求重投）。
  /// emit: facade [emitReconnectSuccess]；
  /// 订阅: 离线补偿逻辑（pending 重投、消息重发）。
  final _reconnectSuccessController =
      StreamController<ReconnectSuccessEvent>.broadcast();

  /// 业务响应事件流（单请求 RPC 回包，含 requestId 路由）。
  /// emit: isolate 经 facade [routeRaw] 路由；
  /// 订阅: [GrpcCaller]（按 requestId 派发到对应 pending completer）。
  final _responseEventController = StreamController<ResponseEvent>.broadcast();

  /// 解码后的服务端推送事件流（DecodedPushEvent，已剥离 Envelope 边界）。
  /// emit: isolate 经 facade [routeRaw] 路由；
  /// 订阅: 推送分发器（PushDispatcher → 各业务 Repository 的本地 Stream）。
  final _decodedPushEventController =
      StreamController<DecodedPushEvent>.broadcast();

  /// 单请求级错误事件流（如"连接未就绪"直接回失败给某 requestId）。
  /// emit: isolate 经 facade [routeRaw] 路由（区别于 [onConnectionEvent] 的连接级 error）；
  /// 订阅: [GrpcCaller]（仅失败对应 pending 请求，不触发全局 drain）。
  final _errorEventController = StreamController<ErrorEvent>.broadcast();

  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventController.stream;
  Stream<void> get onPongEvent => _pongEventController.stream;

  /// 连接态布尔流（true=connected，false=其余态）。
  /// 由 [onConnectionEvent] 派生（map），不再单独广播——上游只需 emit 详细事件，
  /// bool 流自然投影出来，消除"每次状态变更双流各播一次"的重复广播。
  /// 订阅: UI 调试态（connection_debug_state）、[GrpcConnection] 公开流供页面感知。
  /// 与 caller 退订 bool 流同理：粗粒度投影可由细粒度事件统一派生。
  Stream<bool> get onConnectionStateChanged =>
      _connectionEventController.stream
          .map((e) => e.type == ConnectionStateType.connected);
  Stream<ReconnectSuccessEvent> get onReconnectSuccess =>
      _reconnectSuccessController.stream;
  Stream<ResponseEvent> get onResponseEvent => _responseEventController.stream;
  Stream<DecodedPushEvent> get onDecodedPushEvent =>
      _decodedPushEventController.stream;
  Stream<ErrorEvent> get onErrorEvent => _errorEventController.stream;

  /// 广播连接状态事件（原 `_handleConnectionState` 顶部的 add）。
  void emitConnectionEvent(ConnectionStateEvent event) {
    if (!_connectionEventController.isClosed) {
      _connectionEventController.add(event);
    }
  }

  /// 广播重连成功事件（触发离线补偿）。
  void emitReconnectSuccess(ReconnectSuccessEvent event) {
    if (!_reconnectSuccessController.isClosed) {
      _reconnectSuccessController.add(event);
    }
  }

  /// 入站业务事件路由（原 `_onIsolateEvent` 的 typed 分支 1:1 迁移）。
  void routeRaw(dynamic event) {
    switch (event) {
      case ResponseEvent _:
        if (!_responseEventController.isClosed) {
          _responseEventController.add(event);
        }
      case DecodedPushEvent _:
        if (!_decodedPushEventController.isClosed) {
          _decodedPushEventController.add(event);
        }
      case PongEvent _:
        if (!_pongEventController.isClosed) _pongEventController.add(null);
      case ErrorEvent e:
        if (!_errorEventController.isClosed) _errorEventController.add(e);
    }
  }

  /// 关闭全部 controller（dispose 路径）。
  Future<void> close() async {
    await _connectionEventController.close();
    await _pongEventController.close();
    await _reconnectSuccessController.close();
    await _responseEventController.close();
    await _decodedPushEventController.close();
    await _errorEventController.close();
  }
}
