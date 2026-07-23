import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

import 'fakes/fake_grpc_connection.dart';

/// CONN-06 重连成功事件单元测试（Phase 23 Plan-3b Task 8）。
///
/// 验证 [GrpcConnection] 的 `onReconnectSuccess` Stream API 表面正确。
/// 由于 `FakeGrpcConnection` 不调用内部 `_handleConnectionState`，
/// 无法直接测试「重连成功时触发事件」的完整路径——该路径由集成测试覆盖。
void main() {
  group('GrpcConnection CONN-06', () {
    test('onReconnectSuccess 暴露为可订阅 Stream', () {
      final connection = FakeGrpcConnection();
      expect(connection.onReconnectSuccess, isNotNull);
      connection.dispose();
    });

    test('onReconnectSuccess 是 broadcast（多个订阅者互不干扰）', () async {
      final connection = FakeGrpcConnection();
      final sub1 = connection.onReconnectSuccess.listen((_) {});
      final sub2 = connection.onReconnectSuccess.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await sub1.cancel();
      await sub2.cancel();
      connection.dispose();
    });

    test('FakeGrpcConnection 不自动触发 onReconnectSuccess', () async {
      final connection = FakeGrpcConnection();
      final received = <ReconnectSuccessEvent>[];
      final sub = connection.onReconnectSuccess.listen(received.add);

      await Future<void>.delayed(Duration.zero);
      expect(received, isEmpty, reason: 'FakeGrpcConnection 不触发重连成功事件');

      await sub.cancel();
      connection.dispose();
    });

    test('ReconnectSuccessEvent 字段构造正确', () {
      final event = ReconnectSuccessEvent(
        reconnectedAt: DateTime(2026, 6, 19, 10, 0, 0),
      );
      expect(event.reconnectedAt, equals(DateTime(2026, 6, 19, 10, 0, 0)));
    });

    test('onConnectionStateChanged 暴露为可订阅 Stream', () {
      final connection = FakeGrpcConnection();
      expect(connection.onConnectionStateChanged, isNotNull);
      connection.dispose();
    });

    test('onConnectionStateChanged 是 broadcast', () async {
      final connection = FakeGrpcConnection();
      final sub1 = connection.onConnectionStateChanged.listen((_) {});
      final sub2 = connection.onConnectionStateChanged.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await sub1.cancel();
      await sub2.cancel();
      connection.dispose();
    });
  });
}
