// ConnectionDebugPage smoke 测试（Phase 27 D-03 + A3 修复）。
//
// A3 修复：原 test 只 override connectionHealthMonitorProvider；A3 引入
// connectionDebugStateProvider 后，Notifier build 内 ref.watch 全部 3 个
// Provider + 1 metrics，统一 override 全部 + 注入 fake。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/widgets/debug/connection_debug_page.dart';

import '../../services/grpc/fakes/fake_grpc_caller.dart';
import '../../services/grpc/fakes/fake_grpc_connection.dart';

/// 子类化 ConnectionHealthMonitor：屏蔽内部订阅（不发 PING / 不 listen onConnectionEvent）。
///
/// 设计：A3 后 page 通过 connectionDebugStateProvider 间接 watch monitor，
/// 真实 ConnectionHealthMonitor 构造时启动 HeartbeatService + 订阅 onConnectionEvent，
/// 测试环境只关心 page 渲染 label，不关心 health 内部 state。
class _TestableMonitor extends ConnectionHealthMonitor {
  _TestableMonitor(super.connection);

  @override
  ConnectionHealth get currentHealth => ConnectionHealth.initial;

  @override
  Duration get currentUptime => Duration.zero;

  @override
  Stream<ConnectionEvent> get events => const Stream<ConnectionEvent>.empty();
}

/// kReleaseMode 等价 stub：直接返回 initial，不订阅任何流。
class _FakeMetricsNotifier extends ConnectionMetricsNotifier {
  @override
  ConnectionMetrics build() => ConnectionMetrics.initial;
}

void main() {
  group('ConnectionDebugPage（debug 模式渲染）', () {
    testWidgets('页面挂载后渲染所有 expected label', (tester) async {
      final fakeConnection = FakeGrpcConnection();
      final fakeCaller = FakeGrpcCaller(connection: fakeConnection);

      // 用足够大的 viewport 让 ListView 渲染所有 section
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // A3 fix: 全部 override，避免真实 gRPC 初始化
            connectionHealthMonitorProvider.overrideWithValue(
              _TestableMonitor(fakeConnection),
            ),
            grpcConnectionProvider.overrideWithValue(fakeConnection),
            grpcCallerProvider.overrideWithValue(fakeCaller),
            connectionMetricsProvider.overrideWith(
              () => _FakeMetricsNotifier(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ConnectionDebugPage()),
          ),
        ),
      );
      await tester.pump();

      // ConnectionHealth 区段（独有 label）
      expect(find.text('latency'), findsOneWidget);
      expect(find.text('reconnectCount'), findsOneWidget);
      expect(find.text('healthScore'), findsOneWidget);
      expect(find.text('isAuthExpired'), findsOneWidget);
      expect(find.text('isInGrace'), findsOneWidget);

      // ConnectionMetrics 区段（独有 label）
      expect(find.text('totalReconnects'), findsOneWidget);
      expect(find.text('lastRtt'), findsOneWidget);
      expect(find.text('avgRtt'), findsOneWidget);
      expect(find.text('backoffHits'), findsOneWidget);

      // §3 W2 修复：SendBuffer 溢出计数器
      expect(find.text('bufferOverflowDropCount'), findsOneWidget);
      expect(find.text('bufferOverflowRejectCount'), findsOneWidget);

      // Pool / Buffer 区段
      expect(find.text('pendingPoolSize (live)'), findsOneWidget);
      expect(find.text('bufferSize (live)'), findsOneWidget);
    });
  });
}
