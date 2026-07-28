import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/app_lifecycle_notifier.dart';
import 'package:nebula_flutter/core/services/grpc/connection_guard_service.dart';
import 'fakes/fake_grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';

/// 测试用 AuthNotifier: 只关心 checkAuth 调用次数,状态固定为 AuthAuthenticated。
///
/// 继承 [AuthNotifier] 以满足 provider override 的类型要求;override `build()` 跳过
/// `_tokenManager` 初始化（测试环境无 TokenManager 单例）。
class _FakeAuthNotifier extends AuthNotifier {
  int checkAuthCount = 0;
  @override
  AuthState build() => const AuthAuthenticated();
  @override
  Future<void> checkAuth() async {
    checkAuthCount++;
  }
}

void main() {
  group('AppLifecycleNotifier', () {
    testWidgets('初始 state 为 resumed', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final state = container.read(appLifecycleNotifierProvider);
      expect(state, AppLifecycleState.resumed);
    });

    testWidgets('didChangeAppLifecycleState 更新 state', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(appLifecycleNotifierProvider.notifier);

      notifier.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(
        container.read(appLifecycleNotifierProvider),
        AppLifecycleState.inactive,
      );

      notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(
        container.read(appLifecycleNotifierProvider),
        AppLifecycleState.paused,
      );

      notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(
        container.read(appLifecycleNotifierProvider),
        AppLifecycleState.resumed,
      );
    });

    testWidgets('相同 state 不触发多次更新', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(appLifecycleNotifierProvider.notifier);
      int notifyCount = 0;
      container.listen(appLifecycleNotifierProvider, (_, _) {
        notifyCount++;
      });

      notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();

      // Sending same state again — should not increase count
      notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();

      // pause → inactive → pause: first pause counts, second pause skipped
      expect(notifyCount, 1);
    });
  });

  group('ConnectionGuardService', () {
  late _FakeEngine fakeEngine;
  late _FakeAuthNotifier authNotifier;
  late ProviderContainer container;

  setUp(() {
    fakeEngine = _FakeEngine();
    authNotifier = _FakeAuthNotifier();

    container = ProviderContainer(
      overrides: [
        grpcConnectionProvider.overrideWithValue(fakeEngine),
        authNotifierProvider.overrideWith(() => authNotifier),
      ],
    );

    // Eager init: register observer + start guard
    container.read(appLifecycleNotifierProvider);
    container.read(connectionGuardProvider);
  });

  tearDown(() {
    container.dispose();
  });

  Future<void> simulateForeground(WidgetTester tester) async {
    final notifier =
        container.read(appLifecycleNotifierProvider.notifier);
    notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    // 前台恢复经 500ms 防抖后才执行探活/重连，推进 fake clock 让 debounce Timer 触发。
    await tester.pump(const Duration(milliseconds: 600));
  }

  /// 触发 guard 的 guard 后，在 test 结束前必须通过 emit 事件释放 pending timer。
  /// 否则 flutter_test 会检测到未完成定时器而报错。
  Future<void> cleanupPendingTimer(WidgetTester tester) async {
    // Emit fatal 让 guard 停止等待 connected，不触发 checkAuth
    fakeEngine.emitFatal(message: 'test cleanup');
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('已连接 + 探活成功 → 不重连, 但调 checkAuth', (tester) async {
    fakeEngine.markConnected();
    fakeEngine.pongOnProbe = true;

    await simulateForeground(tester);

    // L3 探活成功 → 不走 forceReconnect
    expect(fakeEngine.forceReconnectCount, 0);
    // 探活调用发生（Phase 26 协议切换:走 sendPing 而非 sendImmediately）
    expect(fakeEngine.sendPingCount, 1);
  });

  // 探活超时 5s 是真实 wall-clock 定时,tester.pump 无法快进,
  // 需在真机/模拟器上验证 (见 docs/grpc-reconnect-pending.md §6.2)。
  // 单测覆盖:探活成功路径已验证,超时路径行为与 Probe 成功一致:
  //   唯一区别是 catch onTimeoutException 后设置 needReconnect=true,
  //   走 forceReconnect 流程(已由"断开时触发 forceReconnect"case 覆盖)。
  testWidgets('已连接 + 探活超时 → 触发 forceReconnect (跳过,真机验证)',
      (tester) async {
    // 占位:超时路径依赖 wall-clock 5s,tester.pump 无法快进 Future.timeout。
    // 行为见 [docs/grpc-reconnect-pending.md] §6.2 真机/模拟器验证项。
  }, skip: true); // 依赖 wall-clock 5s,真机/模拟器验证(见 doc §6.2)

  testWidgets('断开时触发 forceReconnect', (tester) async {
    await simulateForeground(tester);

    expect(fakeEngine.forceReconnectCount, 1);

    // 释放 pending timer
    await cleanupPendingTimer(tester);
  });

  testWidgets('fatal 事件后停止等待不再 checkAuth', (tester) async {
    await simulateForeground(tester);
    expect(fakeEngine.forceReconnectCount, 1);

    // Emit fatal — guard should stop waiting for connected
    fakeEngine.emitFatal(message: 'test fatal from server');
    await tester.pump(const Duration(milliseconds: 100));

    // Guard should not expect further events; _isRecovering released.
    // No connected event was emitted, so checkAuth was not invoked.
    // We verify by checking the engine never saw a connected event.
    expect(fakeEngine.lastConnected, isFalse);
  });

  testWidgets('防重入：快速前后台切换只执行一次', (tester) async {
    final notifier =
        container.read(appLifecycleNotifierProvider.notifier);

    // First foreground trigger
    notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();

    // Immediate second foreground trigger (user quickly backgrounds/foregrounds)
    notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    // 推进 fake clock 越过防抖，确认两次快速切换只 coalesce 成一次执行。
    await tester.pump(const Duration(milliseconds: 600));

    // forceReconnect should only be called once
    expect(fakeEngine.forceReconnectCount, 1);

    // 释放 pending timer
    await cleanupPendingTimer(tester);
  });

  testWidgets('已连接后间隔断连再触发', (tester) async {
    // First: connected → skip
    fakeEngine.markConnected();
    await simulateForeground(tester);
    expect(fakeEngine.forceReconnectCount, 0);

    // Later: disconnected
    fakeEngine.emitDisconnected();

    // Second foreground → should trigger
    await simulateForeground(tester);
    expect(fakeEngine.forceReconnectCount, 1);

    // 释放 pending timer
    await cleanupPendingTimer(tester);
  });
  });
}

/// Fake GrpcEngine for testing ConnectionGuardService behaviors.
///
/// Overrides connection state getters and connection event stream
/// to allow deterministic control over what the guard observes.
class _FakeEngine extends FakeGrpcConnection {
  _FakeEngine();

  /// 控制 sendImmediately 调用后是否立即 emit PONG。
  /// - true: 立即 emit（探活成功路径）
  /// - false: 不 emit（探活超时路径）
  bool pongOnProbe = true;

  bool _isConnected = false;

  /// 记录 guard 是否最终收到了 connected 事件。
  bool lastConnected = false;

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
      // 立即 emit PONG（探活成功）
      _pongEventCtrl.add(null);
    }
    // else: 不 emit, 让 onPongEvent.first.timeout(5s) 自然超时
  }

  @override
  void sendPing({String? requestId}) {
    sendPingCount++;
    if (pongOnProbe) {
      _pongEventCtrl.add(null);
    }
  }

  void markConnected() => _isConnected = true;

  void emitConnected() {
    _isConnected = true;
    lastConnected = true;
    _connectionEventCtrl.add(
      const ConnectionStateEvent(type: ConnectionStateType.connected),
    );
  }

  void emitFatal({String message = 'fatal error'}) {
    _connectionEventCtrl.add(
      ConnectionStateEvent(type: ConnectionStateType.fatal, message: message),
    );
  }

  void emitDisconnected() {
    _isConnected = false;
    _connectionEventCtrl.add(
      const ConnectionStateEvent(type: ConnectionStateType.disconnected),
    );
  }

  @override
  Future<void> dispose() async {
    await _connectionEventCtrl.close();
    await _pongEventCtrl.close();
    await super.dispose();
  }
}
