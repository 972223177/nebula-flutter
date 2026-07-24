// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/errors/heartbeat_failure.dart';
import 'package:nebula_flutter/core/services/grpc/heartbeat_service.dart';

import 'fakes/fake_grpc_connection.dart';

/// 确定性 Random：固定返回值，避免 jitter 不确定性。
///
/// 行为对齐 `dart:math.Random`：
/// - `nextInt(max <= 0)` 抛 `ArgumentError`（而非 `value % 0` 抛 `UnsupportedError`），
///   与生产环境 real Random 一致。
class _FixedRandom implements Random {
  final int value;
  const _FixedRandom(this.value);

  @override
  bool nextBool() => value.isOdd;

  @override
  double nextDouble() => value.toDouble();

  @override
  int nextInt(int max) {
    if (max <= 0) {
      throw ArgumentError.value(max, 'max', 'must be positive');
    }
    return value % max;
  }
}

/// 用 Completer 等待下一次 PING（替代 Future.delayed，避免时序不稳定）。
Future<void> _waitForNextPing(FakeGrpcConnection conn) {
  final completer = Completer<void>();
  final initial = conn.sendPingCount;
  // 轮询直到 sendPingCount 增加（每 5ms 检查一次，最多 500ms）
  Timer.periodic(const Duration(milliseconds: 5), (timer) {
    if (conn.sendPingCount > initial) {
      timer.cancel();
      if (!completer.isCompleted) completer.complete();
    } else if (timer.tick > 100) {
      // 100 次 * 5ms = 500ms 超时
      timer.cancel();
      if (!completer.isCompleted) completer.completeError(TimeoutException);
    }
  });
  return completer.future.timeout(const Duration(seconds: 1), onTimeout: () {
    throw TimeoutException('PING 未在 1s 内触发');
  });
}

void main() {
  group('HeartbeatService core behavior', () {
    test('start() → minInterval 后触发 PING', () async {
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        pongTimeout: const Duration(milliseconds: 50),
        random: const _FixedRandom(0),
      );
      service.start();
      await _waitForNextPing(conn);
      expect(conn.sendPingCount, 1);
      await service.dispose();
      await conn.dispose();
    });

    test('start() 幂等 — 多次调用只产生一个 Timer', () async {
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        pongTimeout: const Duration(milliseconds: 50),
        random: const _FixedRandom(0),
      );
      service.start();
      service.start();
      service.start();
      await _waitForNextPing(conn);
      expect(conn.sendPingCount, 1, reason: '幂等 start 不重复 PING');
      await service.dispose();
      await conn.dispose();
    });

    test('stop() 后无更多 PING', () async {
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        pongTimeout: const Duration(milliseconds: 50),
        random: const _FixedRandom(0),
      );
      service.start();
      await _waitForNextPing(conn);
      expect(conn.sendPingCount, 1);
      service.stop();
      final before = conn.sendPingCount;
      // 等待 100ms（> 2 个心跳周期）确认 stop 生效
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(conn.sendPingCount, before, reason: 'stop 后 timer 已取消');
      await service.dispose();
      await conn.dispose();
    });

    test('PONG 到达 → onPongReceived 回调被调用', () async {
      Duration? capturedRtt;
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        pongTimeout: const Duration(milliseconds: 50),
        random: const _FixedRandom(0),
        onPongReceived: (rtt) => capturedRtt = rtt,
      );
      service.start();
      await _waitForNextPing(conn);
      // PING 已发，_lastPingAt 已设置；现在发 PONG
      conn.pongEventController.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(capturedRtt, isA<Duration>(), reason: 'PONG 触发回调');
      await service.dispose();
      await conn.dispose();
    });

    test('PONG 超时 → onPongTimeout 回调被调用（PongTimeoutHeartbeatFailure）',
        () async {
      HeartbeatFailure? captured;
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        pongTimeout: const Duration(milliseconds: 30),
        random: const _FixedRandom(0),
        onPongTimeout: (f) => captured = f,
      );
      service.start();
      await _waitForNextPing(conn);
      // 不发 PONG，等 30ms 超时
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(captured, isA<PongTimeoutHeartbeatFailure>(),
          reason: 'PONG 超时触发回调');
      await service.dispose();
      await conn.dispose();
    });

    test('PONG 超时后心跳自动停止', () async {
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        pongTimeout: const Duration(milliseconds: 30),
        random: const _FixedRandom(0),
        onPongTimeout: (_) {},
      );
      service.start();
      await _waitForNextPing(conn);
      // 等待超时 + 一段时间
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final after = conn.sendPingCount;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(conn.sendPingCount, after,
          reason: '超时后 stop()，不再 PING');
      await service.dispose();
      await conn.dispose();
    });

    test('dispose() → 取消 PONG 订阅 + 取消 Timer', () async {
      Duration? rtt;
      final conn = FakeGrpcConnection();
      final service = HeartbeatService(
        conn,
        minInterval: const Duration(milliseconds: 20),
        maxInterval: const Duration(milliseconds: 20),
        random: const _FixedRandom(0),
        onPongReceived: (r) => rtt = r,
      );
      service.start();
      await _waitForNextPing(conn);
      await service.dispose();
      // dispose 后 PONG 订阅已取消
      conn.pongEventController.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rtt, isNull, reason: 'dispose 后 PONG 不触发回调');
      await conn.dispose();
    });
  });
}
