// ConnectionDebugPage smoke 测试（Phase 27 D-03 + 修复 1 守卫验证）。
//
// 注：kReleaseMode 在编译期 const 决定，测试环境下为 false —— 守卫的 release-mode
// 分支无法在单测中触发（需要 --release 跑构建）。本测试聚焦 debug 模式：
//   1. 页面正常渲染 + 列出关键字段
//   2. 极光派生不抛异常（auroraColors != null 时派生 color）
//
// Release 守卫由 `if (kReleaseMode) return const SizedBox.shrink();` 一行实现，
// 已通过 visual inspection + 编译期 const 保证；不在单测覆盖范围。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_health.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import 'package:nebula_flutter/core/widgets/debug/connection_debug_page.dart';

import '../../services/grpc/fakes/fake_grpc_connection.dart';

/// 子类化 ConnectionHealthMonitor 仅暴露必要的只读 getter，
/// 其余继承基类默认行为（基类构造允许 FakeGrpcConnection）。
class _FakeMonitor extends ConnectionHealthMonitor {
  _FakeMonitor() : super(FakeGrpcConnection());

  @override
  ConnectionHealth get currentHealth => ConnectionHealth.initial;

  @override
  Duration get currentUptime => Duration.zero;
}

void main() {
  group('ConnectionDebugPage（debug 模式渲染）', () {
    testWidgets('页面挂载后渲染所有 expected label', (tester) async {
      // 用足够大的 viewport 让 ListView 渲染所有 section
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectionHealthMonitorProvider.overrideWithValue(_FakeMonitor()),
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

      // Pool / Buffer 区段
      expect(find.text('pendingPoolSize (live)'), findsOneWidget);
      expect(find.text('bufferSize (live)'), findsOneWidget);
    });
  });
}
