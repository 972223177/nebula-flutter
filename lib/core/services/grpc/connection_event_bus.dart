import 'dart:async';

import 'grpc_isolate_event.dart';

/// 连接事件总线：持有 7 个 typed StreamController 并负责入站事件的路由分发。
///
/// 从 [GrpcConnection] 抽出的独立子组件：
/// - 7 个 `onXxx` getter 对应 facade 的公开事件流；
/// - [routeRaw] 是 `_onIsolateEvent` switch 的 1:1 迁移，将
///   ResponseEvent / DecodedPushEvent / PongEvent / ErrorEvent 路由到对应 controller
///   （ConnectionStateEvent 不在此路由，由 facade 拦截编排）；
/// - [emitConnectionEvent] / [emitState] / [emitReconnectSuccess] 供 facade
///   编排时广播。
///
/// 所有 emit / route 方法内部均守卫 `isClosed`，dispose 后调用安全（不抛错）。
class ConnectionEventBus {
  final _connectionEventController =
      StreamController<ConnectionStateEvent>.broadcast();
  final _pongEventController = StreamController<void>.broadcast();
  final _stateChangedController = StreamController<bool>.broadcast();
  final _reconnectSuccessController =
      StreamController<ReconnectSuccessEvent>.broadcast();
  final _responseEventController = StreamController<ResponseEvent>.broadcast();
  final _decodedPushEventController =
      StreamController<DecodedPushEvent>.broadcast();
  final _errorEventController = StreamController<ErrorEvent>.broadcast();

  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventController.stream;
  Stream<void> get onPongEvent => _pongEventController.stream;
  Stream<bool> get onConnectionStateChanged => _stateChangedController.stream;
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

  /// 广播连接态 true/false（原 `_markConnected` / `_markDisconnected` 的 add）。
  void emitState(bool connected) {
    if (!_stateChangedController.isClosed) {
      _stateChangedController.add(connected);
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

  /// 关闭全部 7 个 controller（dispose 路径）。
  Future<void> close() async {
    await _connectionEventController.close();
    await _pongEventController.close();
    await _stateChangedController.close();
    await _reconnectSuccessController.close();
    await _responseEventController.close();
    await _decodedPushEventController.close();
    await _errorEventController.close();
  }
}
