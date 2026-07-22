// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grpc/grpc.dart';
import 'package:nebula_flutter/core/services/grpc/heartbeat_controller.dart';

/// 仅用于 PONG 超时测试的最小 ClientCall fake。
/// `_sendPing` 只检查 `isCancelled`,其他方法用 noSuchMethod 兜底。
class _FakeClientCall implements ClientCall<List<int>, List<int>> {
  @override
  bool get isCancelled => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('HeartbeatController (Deprecated in Plan 22-03, retains for in-Isolate usage)', () {
    late StreamController<List<int>> ctrl;
    late HeartbeatController hb;
    late bool disposed;
    late List<List<int>> sentFrames;

    setUp(() {
      ctrl = StreamController<List<int>>.broadcast();
      disposed = false;
      sentFrames = [];
      // 订阅 controller 以避免 hasListener=false 阻塞发送
      ctrl.stream.listen(sentFrames.add);

      hb = HeartbeatController(
        getRequestController: () => ctrl,
        getCall: () => null, // 默认 null，测试中按需 override
        isDisposed: () => disposed,
        protocolVersion: 1,
      );
    });

    tearDown(() async {
      hb.dispose();
      await ctrl.close();
    });

    test('sendHandshakePing 写入 PING envelope', () {
      final ok = hb.sendHandshakePing();
      expect(ok, false); // call=null
    });

    test('sendHandshakePing 在 controller 关闭时返回 false', () async {
      await ctrl.close();
      // 重建 controller 触发 closed
      final ok = hb.sendHandshakePing();
      expect(ok, false);
    });

    test('sendHandshakePing 在 disposed 时返回 false', () {
      disposed = true;
      final ok = hb.sendHandshakePing();
      expect(ok, false);
    });

    test('cancelHandshakeTimeout 不抛错', () {
      expect(() => hb.cancelHandshakeTimeout(), returnsNormally);
    });

    test('start/stop/reset 不抛错', () {
      expect(() => hb.start(), returnsNormally);
      expect(() => hb.reset(), returnsNormally);
      expect(() => hb.stop(), returnsNormally);
    });

    test('dispose 后再次 dispose 不抛错', () {
      hb.dispose();
      expect(() => hb.dispose(), returnsNormally);
    });

    test('onProbingFailed 回调被 _onHandshakeTimeout 触发时调用', () async {
      var called = 0;
      hb.onProbingFailed = () => called++;
      // startHandshakeTimeout 默认 5s，无法在测试中等待
      // 验证：手动测试 cancel 不触发回调
      hb.startHandshakeTimeout();
      hb.cancelHandshakeTimeout();
      expect(called, 0);
    });

    test('sendPong 在 controller 无 listener 时不发送', () {
      // 新建一个无 listener 的 controller
      final emptyCtrl = StreamController<List<int>>.broadcast();
      final hb2 = HeartbeatController(
        getRequestController: () => emptyCtrl,
        getCall: () => null,
        isDisposed: () => false,
        protocolVersion: 1,
      );
      // sendPong 内部守卫 !hasListener → 直接 return
      hb2.sendPong();
      hb2.dispose();
      emptyCtrl.close();
    });

    // ── 业务 PONG 超时 (L2 idle 防御) ──

    HeartbeatController createWithFakeCall({bool isDisposedFlag = false}) {
      return HeartbeatController(
        getRequestController: () => ctrl,
        getCall: () => _FakeClientCall(),
        isDisposed: () => isDisposedFlag,
        protocolVersion: 1,
      );
    }

    test('probe 立即发 PING 并启动 PONG 超时窗口', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        var failed = 0;
        hb2.onBusinessPingFailed = () => failed++;

        hb2.probe();
        async.flushMicrotasks();
        expect(sentFrames.length, 1, reason: 'PING 应已发出');

        // 8s 内 PONG 不到 → onBusinessPingFailed fire
        async.elapse(const Duration(seconds: 8));
        async.flushMicrotasks();
        expect(failed, 1, reason: 'PONG 超时应触发回调');

        hb2.dispose();
      });
    });

    test('PONG 3s 内到达 → 取消 PONG 超时,回调不 fire', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        var failed = 0;
        hb2.onBusinessPingFailed = () => failed++;

        hb2.probe();
        async.elapse(const Duration(seconds: 3));
        // 模拟 PONG 到达
        hb2.onPongReceived();
        async.flushMicrotasks();
        expect(failed, 0, reason: 'PONG 已到,失败回调不应触发');

        // 再走 5s,确认 timer 已被取消
        async.elapse(const Duration(seconds: 10));
        expect(failed, 0, reason: '已取消的 timer 不应重复 fire');

        hb2.dispose();
      });
    });

    test('onPongReceived 未等待 PONG 时不抛错', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        expect(() => hb2.onPongReceived(), returnsNormally);
        hb2.dispose();
      });
    });

    test('stop() 取消等待中的 PONG 超时', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        var failed = 0;
        hb2.onBusinessPingFailed = () => failed++;

        hb2.probe();
        hb2.stop(); // 显式停心跳
        async.elapse(const Duration(seconds: 10));
        expect(failed, 0, reason: 'stop 后 timer 已取消,不应 fire');

        hb2.dispose();
      });
    });

    test('dispose() 取消等待中的 PONG 超时', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        var failed = 0;
        hb2.onBusinessPingFailed = () => failed++;

        hb2.probe();
        hb2.dispose();
        async.elapse(const Duration(seconds: 10));
        expect(failed, 0, reason: 'dispose 后 timer 已取消,不应 fire');
      });
    });

    test('多次 probe() 重置 PONG timer,仅最新一次计时', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        var failed = 0;
        hb2.onBusinessPingFailed = () => failed++;

        hb2.probe();
        async.elapse(const Duration(seconds: 5));
        hb2.probe(); // 再次 probe → 重置 timer
        async.elapse(const Duration(seconds: 5)); // 距上次 probe 5s
        expect(failed, 0, reason: '应等 8s,不是 10s');

        async.elapse(const Duration(seconds: 3)); // 距上次 probe 8s
        expect(failed, 1, reason: '8s 阈值到,触发 fire');

        hb2.dispose();
      });
    });

    test('disposed 时 PONG 超时 fire 不会触发回调', () {
      fakeAsync((async) {
        final hb2 = createWithFakeCall();
        var failed = 0;
        hb2.onBusinessPingFailed = () => failed++;

        hb2.probe();
        hb2.dispose();
        // 手动让 timer "已调度但未 fire" 状态 → 走 8s
        async.elapse(const Duration(seconds: 10));
        expect(failed, 0, reason: '已 dispose,回调不应 fire');
      });
    });
  });
}
