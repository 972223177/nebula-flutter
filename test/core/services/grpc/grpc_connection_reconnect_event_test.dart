import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// P0-C 回归测试：修复 [ReconnectSuccessEvent] 漏发。
///
/// 旧门控用 `_strategy.wasRetrying`（`_retryCount > 0`），但 `forceReconnect()`
/// 会清零 `_retryCount`，导致 GOAWAY / 前台恢复等恢复路径漏发事件、离线补偿不触发。
///
/// 新门控由连接生命周期状态机派生：仅当 `_lifecycle == dropped`（曾连上后掉线）
/// 时的 `connected` 转移才发射离线补偿；首次连接（initial）与硬重置
/// （[ReconnectReason.hardReset] → 复位为 initial）不发射。
///
/// 注意：[StreamController.broadcast()] 默认 `sync: false`，`add` 把事件投递排到
/// microtask，故每次驱动事件后需 `await Future.delayed(Duration.zero)` 待投递完成再断言。
void main() {
  group('GrpcConnection ReconnectSuccessEvent 门控 (P0-C)', () {
    late GrpcConnection connection;
    late List<ReconnectSuccessEvent> received;
    late StreamSubscription<ReconnectSuccessEvent> sub;

    setUp(() {
      connection = GrpcConnection(getToken: () => 'token');
      received = <ReconnectSuccessEvent>[];
      sub = connection.onReconnectSuccess.listen(received.add);
    });

    tearDown(() async {
      await sub.cancel();
      await connection.dispose();
    });

    ConnectionStateEvent connected() =>
        const ConnectionStateEvent(type: ConnectionStateType.connected);

    /// 待广播流 microtask 投递完成。
    Future<void> flush() => Future<void>.delayed(Duration.zero);

    test('首次连接（冷启动）不触发', () async {
      connection.handleConnectionStateForTest(connected());
      await flush();
      expect(received, isEmpty, reason: '首次连接不应触发离线补偿');
    });

    test('断网恢复（forceReconnect 默认恢复）触发', () async {
      connection.handleConnectionStateForTest(connected()); // 首次，不触发
      await flush();
      received.clear();
      connection.forceReconnect(reason: ReconnectReason.recovery); // 恢复路径（GOAWAY/前台/手动重试）
      connection.handleConnectionStateForTest(connected()); // 重连成功
      await flush();
      expect(received, hasLength(1), reason: '恢复重连应触发离线补偿');
    });

    test('服务端 GOAWAY 后的 forceReconnect 触发（P0-C 主场景）', () async {
      connection.handleConnectionStateForTest(connected());
      await flush();
      received.clear();
      connection.forceReconnect(reason: ReconnectReason.recovery); // 对应 grpc_connection.dart GOAWAY 路径
      connection.handleConnectionStateForTest(connected());
      await flush();
      expect(received, hasLength(1));
    });

    test('switchHost（硬重置）不触发', () async {
      connection.handleConnectionStateForTest(connected()); // 首次
      await flush();
      received.clear();
      // switchHost 内部调用 forceReconnect(reason: ReconnectReason.hardReset)
      connection.switchHost(host: 'other.example.com', port: 9090);
      connection.handleConnectionStateForTest(connected());
      await flush();
      expect(received, isEmpty, reason: '切换 host 不应触发离线补偿');
    });

    test('登出吊销（forceReconnect(hardReset)）不触发', () async {
      connection.handleConnectionStateForTest(connected());
      await flush();
      received.clear();
      connection.forceReconnect(reason: ReconnectReason.hardReset);
      connection.handleConnectionStateForTest(connected());
      await flush();
      expect(received, isEmpty, reason: '登出硬重置不应触发离线补偿');
    });

    test('硬重置后再次正常恢复仍触发（状态可复位）', () async {
      connection.handleConnectionStateForTest(connected()); // 首次
      await flush();
      received.clear();
      connection.forceReconnect(reason: ReconnectReason.hardReset); // 登出
      connection.handleConnectionStateForTest(connected()); // 不触发
      await flush();
      expect(received, isEmpty);

      received.clear();
      connection.forceReconnect(reason: ReconnectReason.recovery); // 再次恢复
      connection.handleConnectionStateForTest(connected()); // 触发
      await flush();
      expect(received, hasLength(1));
    });

    test('断连(disconnected)→重连(connected) 仍触发（timer-retry 路径保留）', () async {
      connection.handleConnectionStateForTest(connected()); // 首次
      await flush();
      received.clear();
      // 模拟普通断连（触发 60s 宽限期，tearDown dispose 会取消）
      connection.handleConnectionStateForTest(
        const ConnectionStateEvent(type: ConnectionStateType.disconnected),
      );
      connection.handleConnectionStateForTest(connected()); // 重连成功
      await flush();
      expect(received, hasLength(1));
    });
  });
}
