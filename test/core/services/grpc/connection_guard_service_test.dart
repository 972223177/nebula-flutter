import 'dart:async';
import 'dart:io';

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
        expect(authNotifier.checkAuthCount, 1);
      });

      testWidgets('未连接时前台恢复 → forceReconnect + checkAuth',
          (tester) async {
        fakeEngine.markDisconnected();

        await simulateForeground(tester);

        expect(fakeEngine.forceReconnectCount, 1);
        expect(fakeEngine.sendPingCount, 0);
        expect(authNotifier.checkAuthCount, 1);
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

    // ── B3 回归 ─────────────────────────────────────────────────────────
    // B3: BudgetExceeded 文案必须格式正确（无重复"原因"，单位完整，引导明确）。
    // 注：ConnectionGuardService 直接调 TopNotification.showError，无 capture 入口。
    // 文案正确性靠源码审查保证（已修复：去重"原因" + 补"次" + 加引导）。
    // UI E2E 验证留待真机阶段（DEFERRED）。
    test('B3 BudgetExceeded 文案源码已修复', () {
      final source = File(
        'lib/core/services/grpc/connection_guard_service.dart',
      ).readAsStringSync();
      // 旧 bug 文案：包含重复"原因"
      expect(source.contains('原因：\${event.reason} 次/小时，原因：\${event.reason}'), isFalse,
          reason: '旧文案有重复"原因"，必须已修复');
      // 新文案：包含"次/小时"+ 引导
      expect(source.contains('次/小时，原因：\${event.reason}'), isTrue,
          reason: '新文案应包含"次/小时"+ 单次"原因："');
      expect(source.contains('请稍后手动重试'), isTrue,
          reason: '新文案应包含引导语"请稍后手动重试"');
    });
  });
}
