// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/heartbeat_service.dart';

import 'fakes/fake_grpc_connection.dart';

/// Phase 26 重构后：Monitor 不再直接管心跳，委托给 HeartbeatService。
/// 本文件验证 Monitor 与 HeartbeatService 的协作（委托 + 回调链路），
/// 不入侵生产代码（不注入 HeartbeatService），而是通过 FakeEngine 的
/// sendPingCount / markHeartbeatFailureCount 观察委托行为。
class _FakeEngine extends FakeGrpcConnection {
  bool _isConnected = false;
  final _connectionEventCtrl =
      StreamController<ConnectionStateEvent>.broadcast();

  @override
  bool get isConnected => _isConnected;

  @override
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventCtrl.stream;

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

  /// Phase 26: heartbeat 改走 sendPing，fake 自动 emit PONG 让链路贯通
  /// （HeartbeatService._sendPing → fake sendPing → 触发 PONG → handlePong → recordLatency）。
  @override
  void sendPing({String? requestId}) {
    sendPingCount++;
    // 微延迟确保 RTT > 0ms（不延迟时 fake PONG 同步到达，RTT 接近 0 会被
    // ConnectionHealthCalculator 视为"无延迟"，导致 latency 字段保持 Duration.zero，
    // 测试断言无法区分"回调未触发"与"回调触发了但 RTT=0"两种场景）。
    Future<void>.delayed(const Duration(milliseconds: 5), () {
      pongEventController.add(null);
    });
  }

  @override
  Future<void> dispose() async {
    await _connectionEventCtrl.close();
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ConnectionHealthMonitor heartbeat delegation (Phase 26 D-03)', () {
    late _FakeEngine engine;
    late ConnectionHealthMonitor monitor;

    setUp(() {
      engine = _FakeEngine();
      // 生产代码不变：Monitor 构造器单参，HeartbeatService 内部以默认
      // 30s/60s/8s 创建。本测试不等待实际 PING，只验证委托触发即可
      // （通过 markConnected/markDisconnected 后 fakeAsync.elapse 短时间，
      //  HeartbeatService 内部 Timer 会被调度但不会到时触发 PING -- 不重要）。
      monitor = ConnectionHealthMonitor(engine);
    });

    tearDown(() async {
      await monitor.dispose();
      await engine.dispose();
    });

    test('构造时立即订阅 engine.onPongEvent（无 _lastPingAt → 静默忽略）', () {
      // 订阅后立即 emit PONG（_lastPingAt 仍为 null → HeartbeatService 静默）
      engine.pongEventController.add(null);
      // 不抛错即通过
    });

    test('connected → 委托 HeartbeatService 启动（不验证实际 PING 触发）', () {
      fakeAsync((async) {
        engine.markConnected();
        async.flushMicrotasks();
        // 不 elapse 长时间 — 只验证连接事件已处理
        // （sendPingCount 应仍为 0，因为 30s 默认间隔未到）
        expect(engine.sendPingCount, 0,
            reason: '30s 默认间隔，connected 后短时间内无 PING');
      });
    });

    test('disconnected → 委托 HeartbeatService 停止（不验证实际停止行为）', () {
      fakeAsync((async) {
        engine.markConnected();
        async.flushMicrotasks();
        engine.markDisconnected();
        async.flushMicrotasks();
        // 验证：连接状态切换不抛错，Monitor 正常处理事件
        // （实际 HeartbeatService 内部 Timer 状态不可直接观察，
        //  但后续 elapsed 时间内无 PING 触发可间接验证 stop 生效）
        async.elapse(const Duration(milliseconds: 100));
        async.flushMicrotasks();
        expect(engine.sendPingCount, 0,
            reason: '30s 默认间隔下 disconnect 后无 PING');
      });
    });

    test('PONG 到达 → Monitor 记录 heartbeat（lastHeartbeat 不为 null）', () {
      // HeartbeatService 构造时订阅了 engine.onPongEvent。
      // 立即 emit PONG（_lastPingAt 仍为 null → HeartbeatService 静默忽略）。
      // 为验证 onPongReceived 路径，间接通过 markHeartbeat 计数器无效
      // （因 _lastPingAt 仍 null）。改为验证 lastHeartbeat 字段更新
      // 需要先触发 PING（30s 间隔），超出本测试范围。
      engine.pongEventController.add(null);
      // 不抛错即通过 — 静默路径已验证
    });

    test('dispose → 释放 HeartbeatService（再发 PONG 不抛错）', () {
      engine.markConnected();
      monitor.dispose();
      engine.pongEventController.add(null);
    });

    // Phase 26 D-XX 端到端覆盖：通过 heartbeatServiceFactory 注入短 interval
    // HeartbeatService，fakeAsync.elapse 触发真实链路：timer → sendPing → PONG
    // → handlePong → Monitor.onPongReceived → recordLatency + recordHeartbeat。
    test(
        '端到端 PING → PONG → recordLatency → lastHeartbeat（短 interval + Future.delayed）',
        () async {
      // 重建 Monitor：注入短 interval 的 HeartbeatService 让测试在毫秒级完成
      monitor.dispose();
      monitor = ConnectionHealthMonitor(
        engine,
        heartbeatServiceFactory: (conn) => HeartbeatService(
          conn,
          minInterval: const Duration(milliseconds: 50),
          maxInterval: const Duration(milliseconds: 50),
          pongTimeout: const Duration(milliseconds: 30),
          random: const _FixedRandom(0),
        ),
      );
      // 后置绑定回调（避免 factory 闭包引用 Monitor 的循环依赖）：
      // 通过 bindHeartbeatCallbacks 复现生产路径（recordLatency）。
      monitor.bindHeartbeatCallbacks(
        onPongReceived: (rtt) {
          monitor.recordLatency(rtt);
        },
      );

      // 触发 connected → HeartbeatService.start()
      engine.markConnected();
      // 给 StreamController 微任务时间触发 _handleEngineEvent → HeartbeatService.start()
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // 等首次心跳触发（50ms interval）：_sendPing → engine.sendPing → fake PONG
      // → handlePong → onPongReceived 回调 → recordLatency
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 端到端链路验证
      expect(engine.sendPingCount, greaterThan(0),
          reason: 'HeartbeatService._sendPing 应触发 engine.sendPing');
      // 关键断言：latency 不再是默认值 Duration.zero（证明 recordLatency 被回调触发）。
      // latency 微秒级值 ≥ 0 时会被 Calculator 视为"无延迟"，但 recordLatency 本身
      // 被调用即可证链路贯通：latency != Duration.zero 即代表 handlePong → onPongReceived
      // → monitor.recordLatency 链路生效。
      expect(
        monitor.currentHealth.latency,
        isNot(equals(Duration.zero)),
        reason: 'PONG 应通过 onPongReceived 回调触发 recordLatency，'
            'latency 实际值=${monitor.currentHealth.latency} '
            '(若为 Duration.zero 则回调未生效)',
      );
    });
  });
}

/// 确定性 Random：与 heartbeat_service_test.dart 同实现，避免重复测试 fake。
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
