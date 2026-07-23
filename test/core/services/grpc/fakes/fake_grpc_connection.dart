import 'dart:async';

import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// 测试用 FakeGrpcConnection 基类（Plan-3a Task 3, D-09 Connection 暴露）。
///
/// 继承 [GrpcConnection] 但：
/// - `connect()` / `dispose()` / `start()` 改为 no-op（不启动 isolate）
/// - `sendImmediately()` / `markHeartbeatFailure()` / `forceReconnect()` 改为计数器
/// - 暴露 `connectionEventController` / `pongEventController` 供测试 emit 事件
/// - `isConnectedValue` 供测试控制 `isConnected` 返回值
///
/// 测试 fake 继承本类后可 override 需要的方法。
class FakeGrpcConnection extends GrpcConnection {
  FakeGrpcConnection() : super(getToken: () => null);

  /// 测试可控的事件流控制器
  final StreamController<ConnectionStateEvent> connectionEventController =
      StreamController<ConnectionStateEvent>.broadcast();
  final StreamController<void> pongEventController =
      StreamController<void>.broadcast();

  /// 测试可控的连接状态
  bool isConnectedValue = false;

  /// 测试可控的 token
  String? tokenValue;

  /// 调用计数器
  int sendImmediatelyCount = 0;
  int markHeartbeatFailureCount = 0;
  int forceReconnectCount = 0;
  int switchHostCount = 0;

  @override
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      connectionEventController.stream;

  @override
  Stream<void> get onPongEvent => pongEventController.stream;

  @override
  bool get isConnected => isConnectedValue;

  @override
  String? get currentToken => tokenValue;

  @override
  Future<void> connect({bool waitConnected = false}) async {}

  /// no-op: 不启动 isolate（测试不需要真实连接）
  void start() {}

  @override
  Future<void> dispose() async {
    await connectionEventController.close();
    await pongEventController.close();
  }

  @override
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    sendImmediatelyCount++;
  }

  @override
  void markHeartbeatFailure(HeartbeatFailure failure) {
    markHeartbeatFailureCount++;
  }

  @override
  void forceReconnect() {
    forceReconnectCount++;
  }

  @override
  void switchHost({required String host, int port = 0}) {
    switchHostCount++;
  }
}
