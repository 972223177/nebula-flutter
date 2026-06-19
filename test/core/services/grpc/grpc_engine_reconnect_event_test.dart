import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// CONN-06 重连成功事件单元测试。
///
/// 由于 [GrpcEngine] 的 `_retryCount` 是私有字段，无法在测试中直接设置，
/// 完整验证"重连成功时触发事件"需要访问私有状态。当前测试覆盖：
/// 1. API 表面正确（onReconnectSuccess 存在、broadcast stream）
/// 2. 首次连接不触发（wasRetrying=false 路径）
/// 3. 事件类字段完整（userId + reconnectedAt）
///
/// 完整重连路径的端到端验证由集成测试覆盖（参见 fix-reconnect-reuse-isolate）。
void main() {
  group('GrpcEngine CONN-06', () {
    test('onReconnectSuccess 暴露为可订阅 Stream', () {
      final engine = GrpcEngine();
      expect(engine.onReconnectSuccess, isNotNull);
      engine.dispose();
    });

    test('onReconnectSuccess 是 broadcast（多个订阅者互不干扰）', () async {
      final engine = GrpcEngine();
      final sub1 = engine.onReconnectSuccess.listen((_) {});
      final sub2 = engine.onReconnectSuccess.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await sub1.cancel();
      await sub2.cancel();
      engine.dispose();
    });

    test('首次连接成功（wasRetrying=false）不触发 onReconnectSuccess', () async {
      final engine = GrpcEngine();
      final received = <ReconnectSuccessEvent>[];
      final sub = engine.onReconnectSuccess.listen(received.add);

      // 模拟首次 connected 事件：_retryCount=0 → wasRetrying=false
      engine.handleConnectionStateForTest(
        const ConnectionStateEvent(type: 'connected'),
      );
      await Future<void>.delayed(Duration.zero);

      expect(received, isEmpty, reason: '首次连接不应触发重连成功事件');
      await sub.cancel();
      engine.dispose();
    });

    test('ReconnectSuccessEvent 字段构造正确', () {
      final event = ReconnectSuccessEvent(
        userId: 'user-1',
        reconnectedAt: DateTime(2026, 6, 19, 10, 0, 0),
      );
      expect(event.userId, equals('user-1'));
      expect(event.reconnectedAt, equals(DateTime(2026, 6, 19, 10, 0, 0)));
    });
  });
}
