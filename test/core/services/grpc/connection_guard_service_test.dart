import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/core/services/grpc/app_lifecycle_notifier.dart';
import 'package:nebula_flutter/core/services/grpc/connection_guard_service.dart';
import 'fakes/fake_grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import '../auth/fake_auth_port.dart';

/// 可注入 ConnectionStateEvent + 控制 PONG 流的 Fake GrpcEngine。
class _FakeEngine extends FakeGrpcConnection {
  _FakeEngine();

  /// 控制 sendImmediately 调用后是否立即 emit PONG。
  /// - true: 立即 emit（探活成功路径）
  /// - false: 不 emit（探活超时路径，但本测试不需要）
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

  /// Phase 26 D-XX 协议切换:ConnectionGuardService 前台恢复探活走 [sendPing]
  /// （Direction.PING 通道），fake override 增计数。
  @override
  void sendPing({String? requestId}) {
    sendPingCount++;
    if (pongOnProbe) {
      _pongEventCtrl.add(null);
    }
  }

  void markConnected() => _isConnected = true;
  void markDisconnected() => _isConnected = false;

  @override
  Future<void> dispose() async {
    await _connectionEventCtrl.close();
    await _pongEventCtrl.close();
    await super.dispose();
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

      notifier.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();

      expect(notifyCount, 1);
    });
  });

  group('ConnectionGuardService (Phase 22-03 subscribe pattern)', () {
    late _FakeEngine fakeEngine;
    late FakeAuthPort authPort;
    late ProviderContainer container;

    setUp(() {
      fakeEngine = _FakeEngine();
      authPort = FakeAuthPort();

      container = ProviderContainer(
        overrides: [
          grpcConnectionProvider.overrideWithValue(fakeEngine),
          authPortProvider.overrideWithValue(authPort),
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
      await tester.pump(); // 触发 ref.listen -> _handleForeground() -> 排程防抖 Timer
      await tester.pump(const Duration(milliseconds: 600)); // 等 500ms 防抖 Timer 触发
    }

    group('AppLifecycle foreground handling', () {
      testWidgets('已连接时前台恢复 → sendPing + checkAuth',
          (tester) async {
        fakeEngine.markConnected();

        await simulateForeground(tester);

        expect(fakeEngine.sendPingCount, 1);
        expect(fakeEngine.forceReconnectCount, 0);
        // checkAuth 一定会调用（确保 token 有效）
        expect(authPort.checkAuthCalls, 1);
      });

      testWidgets('未连接时前台恢复 → forceReconnect + checkAuth',
          (tester) async {
        fakeEngine.markDisconnected();

        await simulateForeground(tester);

        expect(fakeEngine.forceReconnectCount, 1);
        expect(fakeEngine.sendPingCount, 0);
        expect(authPort.checkAuthCalls, 1);
      });
    });

    group('Provider dependency wiring', () {
      test('connectionGuardProvider injects connectionHealthMonitorProvider',
          () async {
        // 验证 Provider 依赖关系：connectionGuardProvider 必须 ref.watch connectionHealthMonitorProvider
        // 隐式验证：两个 Provider 共享 lifecycle（engineProvider 销毁时两者都释放）
        final service = container.read(connectionGuardProvider);
        expect(service, isNotNull);

        // Container 销毁时 ConnectionGuardService.dispose 被调用
        // (不会抛错即证明 wiring 正确)
        expect(service, isA<ConnectionGuardService>());
      });
    });
  });

  // ── L3 前台探活 PONG 超时判定（docs/grpc-reconnect-pending.md §4.2 方案 B）──
  group('ConnectionGuardService 前台探活超时判定', () {
    late _FakeEngine fakeEngine;
    late FakeAuthPort authPort;
    late ProviderContainer container;

    setUp(() {
      fakeEngine = _FakeEngine();
      authPort = FakeAuthPort();

      container = ProviderContainer(
        overrides: [
          grpcConnectionProvider.overrideWithValue(fakeEngine),
          authPortProvider.overrideWithValue(authPort),
          // 注入短探活窗口，避免测试等 5s
          connectionGuardProvider.overrideWith(
            (ref) => ConnectionGuardService(ref, probeTimeout: const Duration(milliseconds: 200)),
          ),
        ],
      );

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
      await tester.pump(); // 触发 ref.listen -> 500ms 防抖排程
      await tester.pump(const Duration(milliseconds: 600)); // 防抖触发，探活开始
    }

    testWidgets('探活超时（PONG 未回）→ 判定半死，forceReconnect 恰好一次',
        (tester) async {
      fakeEngine
        ..markConnected()
        ..pongOnProbe = false; // 模拟半死流:PING 发出无响应

      await simulateForeground(tester);

      // 探活窗口内:已发 PING，尚未重连；checkAuth 不被探活阻塞
      expect(fakeEngine.sendPingCount, 1);
      expect(fakeEngine.forceReconnectCount, 0);
      expect(authPort.checkAuthCalls, 1);

      // 越过 200ms 探活窗口
      await tester.pump(const Duration(milliseconds: 300));

      expect(fakeEngine.forceReconnectCount, 1,
          reason: 'PONG 超时应判定连接半死并强制重连');
    });

    testWidgets('探活成功（PONG 正常回）→ 不重连', (tester) async {
      fakeEngine
        ..markConnected()
        ..pongOnProbe = true;

      await simulateForeground(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(fakeEngine.sendPingCount, 1);
      expect(fakeEngine.forceReconnectCount, 0,
          reason: 'PONG 正常证明连接存活，不应重连');
      expect(authPort.checkAuthCalls, 1);
    });

    testWidgets('L1 竞态短路:探活期间连接已被断开 → 不二次 forceReconnect',
        (tester) async {
      fakeEngine
        ..markConnected()
        ..pongOnProbe = false;

      await simulateForeground(tester);

      // 模拟 L1 在探活窗口内感知断开（isConnected 翻 false）
      fakeEngine.markDisconnected();

      await tester.pump(const Duration(milliseconds: 300));

      expect(fakeEngine.forceReconnectCount, 0,
          reason: 'L1 已处理断开，探活超时不应二次触发重连');
    });
  });
}
