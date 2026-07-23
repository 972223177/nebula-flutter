import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';

import 'fake_grpc_connection.dart';

/// 测试用 FakeGrpcCaller 基类（Plan-3a Task 4, D-07 Caller 传输抽象）。
///
/// 继承 [GrpcCaller] 但注入 [FakeGrpcConnection]：
/// - `dispose()` 改为 no-op（不取消 stream subscriptions）
/// - `send()` 可被测试 override 返回 fake response
///
/// 测试 fake 继承本类后可 override 需要的方法。
class FakeGrpcCaller extends GrpcCaller {
  FakeGrpcCaller({
    FakeGrpcConnection? connection,
    String? Function()? getToken,
  }) : super(
          connection: connection ?? FakeGrpcConnection(),
          getToken: getToken ?? (() => null),
        );

  @override
  Future<void> dispose() async {}
}
