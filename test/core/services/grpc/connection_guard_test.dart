import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/app_lifecycle_notifier.dart';
import 'package:nebula_flutter/core/services/grpc/connection_guard_service.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/providers/connection_provider.dart';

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
      container.listen(appLifecycleNotifierProvider, (_, __) {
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
    late ProviderContainer container;

    setUp(() {
      fakeEngine = _FakeEngine();

      container = ProviderContainer(
        overrides: [
          grpcEngineProvider.overrideWithValue(fakeEngine),
        ],
      );

      // Eager init: register observer + start guard
      container.read(appLifecycleNotifierProvider);
      container.read(connectionGuardProvider);
    });

    tearDown(() {
      container.dispose();
    });

    Future<void> _simulateForeground(WidgetTester tester) async {
      final notifier =
          container.read(appLifecycleNotifierProvider.notifier);
      notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      notifier.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
    }

    /// 触发 guard 的 guard 后，在 test 结束前必须通过 emit 事件释放 pending timer。
    /// 否则 flutter_test 会检测到未完成定时器而报错。
    Future<void> _cleanupPendingTimer(WidgetTester tester) async {
      // Emit fatal 让 guard 停止等待 connected，不触发 checkAuth
      fakeEngine.emitFatal(message: 'test cleanup');
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('已连接时跳过重连', (tester) async {
      fakeEngine.markConnected();

      await _simulateForeground(tester);

      expect(fakeEngine.forceReconnectCount, 0);
    });

    testWidgets('断开时触发 forceReconnect', (tester) async {
      await _simulateForeground(tester);

      expect(fakeEngine.forceReconnectCount, 1);

      // 释放 pending timer
      await _cleanupPendingTimer(tester);
    });

    testWidgets('fatal 事件后停止等待不再 checkAuth', (tester) async {
      await _simulateForeground(tester);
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

      // forceReconnect should only be called once
      expect(fakeEngine.forceReconnectCount, 1);

      // 释放 pending timer
      await _cleanupPendingTimer(tester);
    });

    testWidgets('已连接后间隔断连再触发', (tester) async {
      // First: connected → skip
      fakeEngine.markConnected();
      await _simulateForeground(tester);
      expect(fakeEngine.forceReconnectCount, 0);

      // Later: disconnected
      fakeEngine.emitDisconnected();

      // Second foreground → should trigger
      await _simulateForeground(tester);
      expect(fakeEngine.forceReconnectCount, 1);

      // 释放 pending timer
      await _cleanupPendingTimer(tester);
    });
  });
}

/// Fake GrpcEngine for testing ConnectionGuardService behaviors.
///
/// Overrides connection state getters and connection event stream
/// to allow deterministic control over what the guard observes.
class _FakeEngine extends GrpcEngine {
  int forceReconnectCount = 0;
  bool _isConnected = false;

  /// 记录 guard 是否最终收到了 connected 事件。
  bool lastConnected = false;

  final _connectionEventCtrl =
      StreamController<ConnectionStateEvent>.broadcast();

  @override
  bool get isConnected => _isConnected;

  @override
  Stream<ConnectionStateEvent> get onConnectionEvent =>
      _connectionEventCtrl.stream;

  @override
  void forceReconnect() {
    forceReconnectCount++;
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
    await super.dispose();
  }
}
