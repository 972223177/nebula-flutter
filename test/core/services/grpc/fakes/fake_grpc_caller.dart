import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';

import 'fake_grpc_connection.dart';

/// 测试用 FakeGrpcCaller 基类（Plan-3a Task 4, D-07 Caller 传输抽象）。
///
/// 继承 [GrpcCaller] 但注入 [FakeGrpcConnection]：
/// - `dispose()` 调 super.dispose() 取消 TTL Timer + stream subscriptions（W4 fix）
/// - `send()` 可被测试 override 返回 fake response
///
/// 测试 fake 继承本类后可 override 需要的方法。
class FakeGrpcCaller extends GrpcCaller {
  FakeGrpcCaller({
    FakeGrpcConnection? connection,
    String? Function()? getToken,
    super.maxBufferSize,
    super.bufferTtl,
    super.overflowStrategy,
  }) : super(
          connection: connection ?? FakeGrpcConnection(),
          getToken: getToken ?? (() => null),
        );

  @override
  Future<void> dispose() async {
    // W4 fix: 调 super.dispose() 取消 TTL Timer + stream subscriptions
    // 原 no-op 会导致 TTL Timer 泄漏（14 个测试文件受影响）
    await super.dispose();
  }
}
