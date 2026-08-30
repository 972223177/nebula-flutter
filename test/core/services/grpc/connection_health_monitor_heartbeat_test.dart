// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'fakes/fake_grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// 可注入 ConnectionStateEvent + PONG 流的 Fake GrpcEngine。
///
/// `ConnectionHealthMonitor` 7adebc1 内部 `HeartbeatService` 默认 30~60s
/// jitter 区间（用 `Random()` 算 jitter）。 测试用 `fakeAsync.elapse(60s)`
/// 真实跨度触发 PING（60s 必然覆盖 30s 边界）。
///
/// 注意: 7adebc1 设计的 `HeartbeatService` 用 `inSeconds` + `Random()` 算
/// jitter — 不可注入确定性 Random,**测试不能**deterministic 测具体
/// 触发时间,只能 verify 区间内行为。
class _FakeEngine extends FakeGrpcConnection {
  _FakeEngine();

  /// 控制 sendPing 调用后是否自动 emit PONG（默认 true 模拟正常路径）。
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
  }

  /// Phase 26 D-XX 协议切换:HeartbeatService 心跳走 [sendPing]
  /// （Direction.PING 通道），而非 [sendImmediately]（`system/ping`）。
  @override
  void sendPing({String? requestId}) {
    sendPingCount++;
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
  group(
    'ConnectionHealthMonitor heartbeat integration (Phase 26)',
    () {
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

      test('connected → 60s 内触发 PING（30~60s jitter 必然覆盖）', () {
        fakeAsync((async) {
          monitor = ConnectionHealthMonitor(engine);
          engine.markConnected();
          async.flushMicrotasks();

          // 60s = max interval 边界（jitter 30~60s 必然 ≤ 60s）
          async.elapse(const Duration(seconds: 60));
          async.flushMicrotasks();
          expect(
            engine.sendPingCount,
            greaterThanOrEqualTo(1),
            reason: 'connected 60s 内 PING 应已发出',
          );
        });
      });

      test('disconnected → 停止 heartbeat timer', () {
        fakeAsync((async) {
          monitor = ConnectionHealthMonitor(engine);
          engine.markConnected();
          async.flushMicrotasks();

          // 等待 PING 触发（30~60s jitter）→ 触发后再 60s
          async.elapse(const Duration(seconds: 60));
          async.flushMicrotasks();
          final pingCountAfterConnect = engine.sendPingCount;

          // 断开连接
          engine.markDisconnected();
          async.flushMicrotasks();

          // 再走 90s，timer 已停，不应再发 PING
          async.elapse(const Duration(seconds: 90));
          async.flushMicrotasks();

          expect(
            engine.sendPingCount,
            pingCountAfterConnect,
            reason: 'disconnected 后 timer 应停止，不应再发 PING',
          );
        });
      });

      test('PONG 到达 → recordLatency (lastHeartbeat 已更新)', () {
        fakeAsync((async) {
          monitor = ConnectionHealthMonitor(engine);
          engine.markConnected();
          async.flushMicrotasks();

          // 60s 触发 PING（autoPONG 触发 _setupPongListener 路径）
          async.elapse(const Duration(seconds: 60));
          async.flushMicrotasks();

          // 验证 lastHeartbeat 已更新（_FakeEngine autoPONG 路径）
          expect(monitor.currentHealth.lastHeartbeat, isNotNull);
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
          monitor = ConnectionHealthMonitor(engine);
          engine.markConnected();
          async.flushMicrotasks();

          // 主动 dispose
          monitor.dispose();
          async.elapse(const Duration(seconds: 90));
          async.flushMicrotasks();
          // dispose 后 PING 计数应不再增长（timer 已取消）
          expect(engine.sendPingCount, 0);
        });
      });

      test('未 connected 时不触发 PING', () {
        monitor = ConnectionHealthMonitor(engine);

        fakeAsync((async) {
          async.elapse(const Duration(seconds: 90));
          async.flushMicrotasks();

          // 初始未连接不应触发 PING
          expect(engine.sendPingCount, 0);
        });
      });

      test('构造时已 connected（首次 connected 事件已丢失）→ 心跳立即启动', () {
        fakeAsync((async) {
          // 复现启动时序 bug：GrpcConnection.connect()（await connected 完成）
          // 先于 HealthMonitor 创建，首次 connected 事件在订阅建立前已发出并
          // 丢失 → 事件路径不会触发 start。engine 已置 connected（事件无人收），
          // 构造后应靠连接快照补启动心跳。
          engine.markConnected();
          monitor = ConnectionHealthMonitor(engine);
          async.flushMicrotasks();

          // 60s = max interval 边界（jitter 30~60s 必然 ≤ 60s）
          async.elapse(const Duration(seconds: 60));
          async.flushMicrotasks();
          expect(
            engine.sendPingCount,
            greaterThanOrEqualTo(1),
            reason: '构造时已 connected 应补启动心跳，60s 内 PING 应已发出',
          );
        });
      });
    },
  );
}
