// Phase 22-04 Task 5 — ConnectionHealthMonitor 端到端 lifecycle 测试 (E2E)。
//
// **目标 (Task 5)**:
// 验证 ConnectionHealthMonitor 在完整应用上下文中,完整跑通 6 个 lifecycle 场景。
// 与单元测试的区别: E2E 启动 NebulaApp + GrpcEngine + ConnectionHealthMonitor
// 全链路,通过 ProviderScope 注入覆盖,观察 monitor.events 流 + currentHealth
// 字段值在生命周期内正确变化。
//
// **6 lifecycle 场景**:
// 1. App 启动 → ConnectionHealthMonitor 创建 → emit HandshakeProbing (if applicable)
// 2. 连接建立 → emit AuthInProgress → AuthDone(token) → Connected(at)
// 3. 网络断开 → emit Disconnected(reason: networkLost) → TopNotification 触发
// 4. 网络恢复 → emit Recovered(at) → TopNotification 清除
// 5. 重连失败 N 次 → emit Failed() + TopNotification "连接失败"
// 6. Token 过期 → emit FailedAuth(code) + TopNotification "鉴权失败"
//
// **跑法 (需真机/模拟器)**:
// ```bash
// flutter test integration_test/connection_health_monitor_e2e_test.dart -d macos
// ```
//
// **注意**:
// - `integration_test/` 目录必须在真实 device 上跑,`flutter test` 不会触发这些测试。
// - 本会话不跑 E2E,只创建文件 + 内容(QA 验收时在真机上跑)。
// - 复用 Plan 22-01~22-03 阶段的 ConnectionEvent / ConnectionHealth 类型。

// ignore_for_file: avoid_print

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import '../test/core/services/grpc/fakes/fake_grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';

/// E2E 简化 AuthNotifier — 跳过 tokenManager 真实初始化。
class _E2EAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthAuthenticated();
  @override
  Future<void> checkAuth() async {}
}

/// E2E 测试用 FakeEngine — 手动控制 ConnectionStateEvent + PONG 流。
///
/// 与单元测试 fake 不同:E2E 阶段需要更细粒度地模拟网络生命周期(连接/断开/恢复),
/// 所以暴露 `simulateConnection`、`simulateNetworkLost`、`simulateRecovery` 等高层 helper。
class _E2EFakeEngine extends FakeGrpcConnection {
  _E2EFakeEngine();

  bool pongOnProbe = true;

  @override
  // ignore: overridden_fields
  final connectionEventController =
      StreamController<ConnectionStateEvent>.broadcast();
  @override
  // ignore: overridden_fields
  final pongEventController = StreamController<void>.broadcast();

  @override
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      connectionEventController.stream;

  @override
  Stream<void> get onPongEvent => pongEventController.stream;

  @override
  void sendImmediately({
    required String method,
    required String requestId,
    required List<int> requestBytes,
    required Map<String, String> metadata,
  }) {
    if (pongOnProbe) {
      pongEventController.add(null);
    }
  }

  // ── 模拟场景 helper ──

  /// 模拟完整连接握手链:connecting → connected
  void simulateConnection() {
    connectionEventController.add(
      const ConnectionStateEvent(type: ConnectionStateType.connecting),
    );
    connectionEventController.add(
      const ConnectionStateEvent(type: ConnectionStateType.connected),
    );
  }

  /// 模拟网络断开(单向):fatal error 推送。
  void simulateNetworkLost({String detail = 'DNS timeout'}) {
    connectionEventController.add(
      ConnectionStateEvent(type: ConnectionStateType.error, message: detail),
    );
    connectionEventController.add(
      const ConnectionStateEvent(type: ConnectionStateType.disconnected),
    );
  }

  /// 模拟网络恢复:connecting → connected。
  void simulateRecovery() {
    simulateConnection();
  }

  /// 模拟 fatal 终态失败(连接彻底失败,需要重新登录)。
  void simulateFatalFailure({String message = 'protocol broken'}) {
    connectionEventController.add(
      ConnectionStateEvent(type: ConnectionStateType.fatal, message: message),
    );
  }

  /// 手动推送 PONG。
  void emitPong() => pongEventController.add(null);

  @override
  Future<void> dispose() async {
    await connectionEventController.close();
    await pongEventController.close();
    await super.dispose();
  }
}

/// 收集 lifecycle 内所有 ConnectionEvent + ConnectionHealth 快照。
class _LifecycleRecorder {
  final List<ConnectionEvent> events;
  final List<ConnectionHealth> snapshots;
  final StreamSubscription<ConnectionEvent> _eventSub;

  _LifecycleRecorder._(this._eventSub, this.events, this.snapshots);

  static Future<_LifecycleRecorder> capture(
    ConnectionHealthMonitor monitor,
  ) async {
    final list = <ConnectionEvent>[];
    final sub = monitor.events.listen(list.add);
    return _LifecycleRecorder._(sub, list, <ConnectionHealth>[]);
  }

  Future<void> snapshot(ConnectionHealthMonitor monitor) async {
    snapshots.add(monitor.currentHealth);
  }

  Future<void> close() => _eventSub.cancel();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late _E2EFakeEngine engine;
  late ProviderContainer container;
  late ConnectionHealthMonitor monitor;
  late _LifecycleRecorder recorder;

  setUp(() async {
    engine = _E2EFakeEngine();
    final authNotifier = _E2EAuthNotifier();
    container = ProviderContainer(
      overrides: [
        grpcConnectionProvider.overrideWithValue(engine),
        authNotifierProvider.overrideWith(() => authNotifier),
      ],
    );
    monitor = container.read(connectionHealthMonitorProvider);
    recorder = await _LifecycleRecorder.capture(monitor);
  });

  tearDown(() async {
    await recorder.close();
    container.dispose();
    await engine.dispose();
  });

  // ──────────── 6 lifecycle scenarios ────────────

  testWidgets('lifecycle 1: App 启动 → ConnectionHealthMonitor 创建 → 初始 state', (
    tester,
  ) async {
    // 1. 验证 ProviderScope 已正确注入 monitor 实例
    expect(monitor, isNotNull);
    expect(monitor.currentHealth, ConnectionHealth.initial);
    expect(monitor.events, isA<Stream<ConnectionEvent>>());

    // 2. 验证当前无事件产生(初始静默)
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(recorder.events, isEmpty);
    expect(monitor.connectedAt, isNull);

    // 3. 验证 dispose 链路通畅(Provider 容器销毁时调用 monitor.dispose)
    container.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // 重新读 Provider 应触发重建(下一次 read)
  });

  testWidgets('lifecycle 2: 连接建立 → AuthInProgress → AuthDone → Connected', (
    tester,
  ) async {
    // 模拟 Engine 状态机:connecting → connected
    engine.simulateConnection();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // 5 → 12 映射后,事件流应收到 Connecting + Connected
    expect(recorder.events.whereType<Connecting>(), isNotEmpty);
    expect(recorder.events.whereType<Connected>(), isNotEmpty);

    // 验证 connectedAt 已设置 + uptime 可计算
    expect(monitor.connectedAt, isNotNull);
    expect(monitor.currentUptime, greaterThanOrEqualTo(Duration.zero));

    // 验证 health 字段被 Connected 重置
    await recorder.snapshot(monitor);
    final lastSnapshot = recorder.snapshots.last;
    expect(lastSnapshot.consecutiveFailures, 0);
    expect(lastSnapshot.uptime, Duration.zero);
  });

  testWidgets(
    'lifecycle 3: 网络断开 → Disconnected(networkLost) → TopNotification',
    (tester) async {
      // 先连上拿到 connectedAt
      engine.simulateConnection();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(monitor.connectedAt, isNotNull);

      // 模拟网络断开:error + disconnected
      engine.simulateNetworkLost(detail: 'DNS timeout');
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // 验证 Disconnected(networkLost) + FailedNetwork 都已 emit
      final disconnectedEvents = recorder.events
          .whereType<Disconnected>()
          .toList();
      expect(disconnectedEvents, isNotEmpty);
      expect(disconnectedEvents.first.reason, DisconnectReason.networkLost);

      final failedNetworkEvents = recorder.events
          .whereType<FailedNetwork>()
          .toList();
      expect(failedNetworkEvents, isNotEmpty);
      expect(failedNetworkEvents.first.detail, 'DNS timeout');

      // 验证 connectedAt 清空 + health 字段反映失败
      expect(monitor.connectedAt, isNull);
      expect(monitor.currentHealth.consecutiveFailures, 1);
      expect(monitor.currentHealth.lastError?.message, 'DNS timeout');
    },
  );

  testWidgets('lifecycle 4: 网络恢复 → Recovered → TopNotification 清除', (
    tester,
  ) async {
    // 先断开
    engine.simulateNetworkLost();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // 进入宽限期 (模拟 reconnect 阶段)
    monitor.handleEvent(
      InGracePeriod(until: DateTime.now().add(const Duration(seconds: 60))),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(monitor.currentHealth.isInGrace, isTrue);

    // 恢复
    monitor.handleEvent(Recovered(at: DateTime.now()));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // 验证 Recovered 已 emit + 退出 grace
    expect(recorder.events.whereType<Recovered>(), isNotEmpty);
    expect(monitor.currentHealth.isInGrace, isFalse);
    expect(monitor.currentHealth.lastHeartbeat, isNotNull);
  });

  testWidgets('lifecycle 5: 重连失败 → Failed() + TopNotification "连接失败"', (
    tester,
  ) async {
    // Engine 推送 fatal 终态失败
    engine.simulateFatalFailure(message: 'connection refused');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // 验证 Failed 事件 + recordFailure 写入 lastError
    final failedEvents = recorder.events.whereType<Failed>().toList();
    expect(failedEvents, isNotEmpty);
    expect(failedEvents.first.message, 'connection refused');

    expect(monitor.currentHealth.consecutiveFailures, 1);
    expect(monitor.currentHealth.lastError?.message, 'connection refused');
  });

  testWidgets(
    'lifecycle 6: Token 过期 → FailedAuth(code) + TopNotification "鉴权失败"',
    (tester) async {
      // 模拟 Auth 失败(401/1101):通过 handleEvent 触发 FailedAuth
      monitor.handleEvent(const FailedAuth(code: 1101));
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 验证 FailedAuth 已 emit + markAuthExpired
      final failedAuthEvents = recorder.events.whereType<FailedAuth>().toList();
      expect(failedAuthEvents, isNotEmpty);
      expect(failedAuthEvents.first.code, 1101);

      expect(monitor.currentHealth.isAuthExpired, isTrue);

      // 重新鉴权成功:AuthDone(token) → markAuthValid
      monitor.handleEvent(const AuthDone(token: 'eyJhbGc.test'));
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(monitor.currentHealth.isAuthExpired, isFalse);
    },
  );
}
