import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_monitor.dart';

/// ConnectionHealthMonitor 底层 Provider（Phase 22 决策 D-09 / D-10）。
///
/// ## 设计
///
/// - **位置**：与 `connection_guard_service.dart` 同目录惯例（Provider 与 service 同文件 / 同目录），
///   区别于 `lib/core/providers/` 的集中式 Provider 目录（项目当前不采用此模式）。
/// - **依赖**：`ref.watch(grpcConnectionProvider)` —— Engine 由 `connection_provider.dart` 暴露，
///   在 Connection 重建（recreate）时本 Monitor 也随之重建（生命周期对齐）。
/// - **dispose**：`ref.onDispose(monitor.dispose)` 确保 Riverpod Provider 容器销毁时
///   取消 Connection 订阅 + 关闭事件流（防 Stream 泄漏）。
///
/// ## UI 端订阅策略 (D-09 / D-10 双 Provider 保留)
///
/// | Provider | 用途 | 典型订阅方 |
/// |---------|------|-----------|
/// | [connectionHealthMonitorProvider] (本 Provider) | **底层**，原始 `Stream<ConnectionEvent>` + `ConnectionHealth` | DevTools / debug overlay / Metrics (Phase 27) |
/// | `connectionGuardProvider` (`connection_guard_service.dart`) | **高级门脸**，叠加 AppLifecycle 前台探活 / 重连 / checkAuth | 前台恢复时的连接保活（不直接弹 UI 提示） |
///
/// **不允许 UI 端直接监听 [GrpcConnection.onConnectionEvent]** —— 该流是细粒度底层事件,
/// 应该被本 Monitor 统一聚合后再暴露（单一信息源，避免监听器各自维护一份 `lastConnected` /
/// `lastAt` 等易脱节的本地状态）。
final connectionHealthMonitorProvider =
    Provider<ConnectionHealthMonitor>((ref) {
  final connection = ref.watch(grpcConnectionProvider);
  final monitor = ConnectionHealthMonitor(connection);
  ref.onDispose(() => monitor.dispose());
  return monitor;
});
