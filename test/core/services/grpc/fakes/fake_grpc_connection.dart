import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';

/// 测试用 FakeGrpcConnection 基类（Plan-3a Task 3, D-09 Connection 暴露）。
///
/// 继承 [GrpcConnection] 但：
/// - `connect()` 改为 no-op（不启动 isolate）
/// - `dispose()` 改为 no-op（不清理 isolate）
/// - `sendImmediately()` / `markHeartbeatFailure()` / `forceReconnect()` 改为计数器
///
/// 测试 fake 继承本类后可 override 需要的方法。
class FakeGrpcConnection extends GrpcConnection {
  FakeGrpcConnection() : super(getToken: () => null);

  /// 调用计数器
  int sendImmediatelyCount = 0;
  int markHeartbeatFailureCount = 0;
  int forceReconnectCount = 0;

  @override
  Future<void> connect({bool waitConnected = false}) async {}

  @override
  Future<void> dispose() async {}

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
}
