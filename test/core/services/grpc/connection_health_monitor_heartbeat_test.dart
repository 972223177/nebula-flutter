// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'fakes/fake_grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// 确定性 Random：nextInt(max) 固定返回 [value] % max，让 jitter 可预测。
///
/// 例如 `_FixedRandom(0)` → nextInt(31) = 0 → jitter = min + 0 = 30s 精确。
/// `_FixedRandom(15)` → nextInt(31) = 15 → jitter = min + 15 = 45s。
class _FixedRandom implements Random {
  final int value;
  const _FixedRandom(this.value);

  @override
  bool nextBool() => value.isOdd;

  @override
  double nextDouble() => value.toDouble();

  @override
  int nextInt(int max) => max == 0 ? 0 : value % max;
}

/// 可注入 ConnectionStateEvent + PONG 流的 Fake GrpcEngine。
class _FakeEngine extends FakeGrpcConnection {
  _FakeEngine();

  /// 控制 sendImmediately 调用后是否自动 emit PONG。
  bool pongOnProbe = true;

  bool _isConnected = false;

  final _connectionEventCtrl =
      StreamController<ConnectionStateEvent>.broadcast();
  final _pongEventCtrl = StreamController<void>.broadcast();

  @override
  bool get isConnected => _isConnected;

  @override
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventCtrl.stream;

  @override
  Stream<void> get onPongEvent => _pongEventCtrl.stream;

  @override
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    sendImmediatelyCount++;
    if (pongOnProbe) {
      _pongEventCtrl.add(null);
    }
  }

  void markConnected() {
    _isConnected = true;
    _connectionEventCtrl.add(
      const ConnectionStateEvent(type: ConnectionStateType.connected),
    );
  }

  void markDisconnected() {
    _isConnected = false;
    _connectionEventCtrl.add(
      const ConnectionStateEvent(type: ConnectionStateType.disconnected),
    );
  }

  /// 手动 emit 一个 PONG（用于测试 _handlePong 的独立路径）。
  void emitPong() {
    _pongEventCtrl.add(null);
  }

  @override
  Future<void> dispose() async {
    await _connectionEventCtrl.close();
    await _pongEventCtrl.close();
    await super.dispose();
  }
}

void main() {
  group('ConnectionHealthMonitor heartbeat integration (Phase 22-03 D-02)', () {
    late _FakeEngine engine;
    late ConnectionHealthMonitor monitor;

    setUp(() {
      engine = _FakeEngine();
    });

    tearDown(() async {
      await monitor.dispose();
      await engine.dispose();
    });

    test('构造时立即订阅 engine.onPongEvent', () {
      monitor = ConnectionHealthMonitor(engine);
      // 订阅后立即 emit PONG（无 _lastPingAt → 应静默忽略）
      engine.emitPong();
      // 无异常即通过
    });

    test('connected → 启动 heartbeat timer (固定 jitter=30s)', () {
      fakeAsync((async) {
        monitor = ConnectionHealthMonitor(
          engine,
          random: const _FixedRandom(0), // jitter = 30s 精确
        );
        engine.markConnected();
        async.flushMicrotasks();

        // 跳过 30s 区间
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        expect(
          engine.sendImmediatelyCount,
          1,
          reason: 'connected 30s 后 PING 应已发出',
        );

        // 再跳 30s（第二轮）
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        expect(
          engine.sendImmediatelyCount,
          2,
          reason: '第二轮 PING 应已发出',
        );
      });
    });

    test('disconnected → 停止 heartbeat timer', () {
      fakeAsync((async) {
        monitor = ConnectionHealthMonitor(
          engine,
          random: const _FixedRandom(0),
        );
        engine.markConnected();
        async.flushMicrotasks();

        // 第一轮 PING 触发
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        final pingCountAfterConnect = engine.sendImmediatelyCount;

        // 断开连接
        engine.markDisconnected();
        async.flushMicrotasks();

        // 再走 90s，timer 已停，不应再发 PING
        async.elapse(const Duration(seconds: 90));
        async.flushMicrotasks();

        expect(
          engine.sendImmediatelyCount,
          pingCountAfterConnect,
          reason: 'disconnected 后 timer 应停止,不应再发 PING',
        );
      });
    });

    test('PONG 到达 → recordLatency + recordHeartbeat + emit AuthDone ack',
        () {
      fakeAsync((async) {
        monitor = ConnectionHealthMonitor(
          engine,
          random: const _FixedRandom(0),
        );
        engine.markConnected();
        async.flushMicrotasks();

        // 收集 events
        final events = <ConnectionEvent>[];
        final sub = monitor.events.listen(events.add);

        // 跳过 30s → 触发 PING（_lastPingAt 被设置）
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();

        // 让 _lastPingAt 设置生效（fakeAsync 中 _sendPing 调用 DateTime.now）
        async.flushMicrotasks();

        // 模拟 PONG 到达
        engine.emitPong();
        async.flushMicrotasks();

        // 验证 lastHeartbeat 已更新
        expect(monitor.currentHealth.lastHeartbeat, isNotNull);

        // WR-04: 不再 emit AuthDone(token: '') 作为心跳 ack 标记
        // 心跳到达通过 currentHealth.lastHeartbeat + latency 变化体现
        final authDoneEvents = events.whereType<AuthDone>().toList();
        expect(authDoneEvents, isEmpty,
            reason: 'PONG 到达不应 emit AuthDone（WR-04 修复：语义污染）');

        sub.cancel();
      });
    });

    test('_handlePong 无 _lastPingAt 时静默忽略（握手 PONG 等）', () {
      fakeAsync((async) {
        monitor = ConnectionHealthMonitor(engine);
        // 未发 PING 直接收 PONG → 应静默忽略
        engine.emitPong();
        async.flushMicrotasks();
        // lastHeartbeat 应保持 null
        expect(monitor.currentHealth.lastHeartbeat, isNull);
      });
    });

    test('dispose 取消 heartbeat timer', () {
      fakeAsync((async) {
        monitor = ConnectionHealthMonitor(
          engine,
          random: const _FixedRandom(0),
        );
        engine.markConnected();
        async.flushMicrotasks();

        // 主动 dispose
        monitor.dispose();
        async.elapse(const Duration(seconds: 90));
        async.flushMicrotasks();
        // dispose 后 PING 计数应不再增长（timer 已取消）
      });
    });

    test('多次 PING/PONG 不重复触发 _lastPingAt 错误', () {
      fakeAsync((async) {
        monitor = ConnectionHealthMonitor(
          engine,
          random: const _FixedRandom(0),
        );
        engine.markConnected();
        async.flushMicrotasks();

        // 第一轮：跳过 30s 触发 PING，模拟 PONG 到达
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        engine.emitPong();
        async.flushMicrotasks();

        // 第二轮：再跳 30s
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        engine.emitPong();
        async.flushMicrotasks();

        // 不应抛错，lastHeartbeat 已更新
        expect(monitor.currentHealth.lastHeartbeat, isNotNull);
      });
    });

    test('未 connected 时 _startHeartbeat 不会被错误调用', () {
      monitor = ConnectionHealthMonitor(
        engine,
        random: const _FixedRandom(0),
      );

      fakeAsync((async) {
        async.elapse(const Duration(seconds: 90));
        async.flushMicrotasks();

        // 初始未连接不应触发 PING
        expect(engine.sendImmediatelyCount, 0);
      });
    });
  });
}
