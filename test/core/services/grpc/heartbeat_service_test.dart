// Phase 26 D-XX — HeartbeatService 单元测试。
//
// **测试目标**:
// 验证 `HeartbeatService` 业务心跳调度逻辑:
// - jitter 区间触发 PING（fakeAsync 跳确定性 interval 触发）
// - PONG 到达 → onPongReceived 回调
// - PONG 超时 → onPongTimeout 回调
// - dispose 取消所有 timer
//
// **不依赖 production code 测试钩子**:
// Pure unit test on HeartbeatService with fakeAsync — no `bindCallbacks` /
// `heartbeatServiceFactory` injection; callbacks constructed at the
// HeartbeatService constructor (7adebc1 design).
//
// **确定性 interval**:
// 7adebc1 实现用 `inSeconds` + `Random.nextInt(span)` 算 jitter。
// 当 `minInterval == maxInterval` 时 span=1 → rand.nextInt(1)=0 → jitter 恒为
// minInterval.inSeconds。本测试用 1s/1s 达到 100% 确定性。
//
// **FakeEngine auto-PONG 关闭**:
// `_FakeEngine` 默认 `pongOnProbe = true`（每次 sendPing 触发 PONG）。
// 但部分 PING 调度测试不关心 PONG，自动 PONG 会让 PONG 超时 timer 触发
// → stop() 中断心跳周期。这种测试在 setUp 关闭 `pongOnProbe`。

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/services/grpc/heartbeat_service.dart';
import 'fakes/fake_grpc_connection.dart';

void main() {
  group('HeartbeatService (Phase 26 D-XX)', () {
    late FakeGrpcConnection conn;

    setUp(() {
      conn = FakeGrpcConnection();
    });

    tearDown(() async {
      await conn.dispose();
    });

    test('start() 后 1s 触发首次 PING（确定性 interval）', () {
      fakeAsync((async) {
        final service = HeartbeatService(
          conn,
          minInterval: const Duration(seconds: 1),
          maxInterval: const Duration(seconds: 1),
          pongTimeout: const Duration(seconds: 30),
          onPongReceived: (_) {},
          onPongTimeout: (_) {},
        );
        service.start();

        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();

        expect(conn.sendPingCount, 1,
            reason: 'start() 1s 后 PING 应已发出');

        service.dispose();
      });
    });

    test('2s 内连续触发 2 次 PING（_sendPing 内部 reschedule）', () {
      fakeAsync((async) {
        final service = HeartbeatService(
          conn,
          minInterval: const Duration(seconds: 1),
          maxInterval: const Duration(seconds: 1),
          // pongTimeout 远大于 interval 避免 PONG 超时干扰
          pongTimeout: const Duration(seconds: 30),
          onPongReceived: (_) {},
          onPongTimeout: (_) {},
        );
        service.start();

        // 1s: 首次 PING → 内部 reschedule 1s 后下一轮
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(conn.sendPingCount, 1);

        // 2s: 第二次 PING
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(conn.sendPingCount, 2);

        service.dispose();
      });
    });

    test('PONG 到达 → onPongReceived 回调', () {
      fakeAsync((async) {
        Duration? capturedRtt;
        final service = HeartbeatService(
          conn,
          minInterval: const Duration(seconds: 1),
          maxInterval: const Duration(seconds: 1),
          pongTimeout: const Duration(seconds: 30),
          onPongReceived: (rtt) => capturedRtt = rtt,
          onPongTimeout: (_) {},
        );
        service.start();

        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(conn.sendPingCount, 1);

        // 手动 emit PONG（不走 autoPONG 路径）
        conn.pongEventController.add(null);
        async.flushMicrotasks();

        expect(capturedRtt, isNotNull,
            reason: 'PONG 到达应触发 onPongReceived 回调');
        expect(capturedRtt, greaterThanOrEqualTo(Duration.zero));

        service.dispose();
      });
    });

    test('PONG 超时 → onPongTimeout 回调（PongTimeoutHeartbeatFailure）', () {
      fakeAsync((async) {
        HeartbeatFailure? capturedFailure;
        final service = HeartbeatService(
          conn,
          minInterval: const Duration(seconds: 1),
          maxInterval: const Duration(seconds: 1),
          pongTimeout: const Duration(milliseconds: 500),
          onPongReceived: (_) {},
          onPongTimeout: (failure) => capturedFailure = failure,
        );
        service.start();

        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(conn.sendPingCount, 1);

        // 跳过 pongTimeout (500ms) 但不 emit PONG → 触发超时
        async.elapse(const Duration(milliseconds: 500));
        async.flushMicrotasks();

        expect(capturedFailure, isNotNull,
            reason: 'PONG 超时应触发 onPongTimeout 回调');
        expect(capturedFailure, isA<PongTimeoutHeartbeatFailure>());

        service.dispose();
      });
    });

    test('PONG 到达 → 取消 PONG 超时 timer（不触发 onPongTimeout）', () {
      fakeAsync((async) {
        var lateTimeoutFired = false;
        final service = HeartbeatService(
          conn,
          minInterval: const Duration(seconds: 1),
          maxInterval: const Duration(seconds: 1),
          pongTimeout: const Duration(milliseconds: 500),
          onPongReceived: (_) {},
          onPongTimeout: (_) => lateTimeoutFired = true,
        );
        service.start();

        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();

        // PONG 到达（在 pongTimeout 500ms 内）
        conn.pongEventController.add(null);
        async.flushMicrotasks();

        // 再走 1s（远超 pongTimeout），不应触发 onPongTimeout
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();

        expect(lateTimeoutFired, isFalse,
            reason: 'PONG 到达后 PONG 超时 timer 应被取消');

        service.dispose();
      });
    });

    test('dispose() 取消 PING timer（不再触发 PING）', () {
      fakeAsync((async) {
        final service = HeartbeatService(
          conn,
          minInterval: const Duration(seconds: 1),
          maxInterval: const Duration(seconds: 1),
          pongTimeout: const Duration(seconds: 30),
          onPongReceived: (_) {},
          onPongTimeout: (_) {},
        );
        service.start();

        service.dispose();

        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();

        expect(conn.sendPingCount, 0,
            reason: 'dispose() 后 PING timer 已取消');
      });
    });
  });
}
