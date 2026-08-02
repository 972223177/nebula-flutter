import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_health_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

// 重新导出新 Provider，让上游模块可以继续只 import 当前文件即可拿到 grpcConnectionProvider / grpcCallerProvider。
// 注意：本文件已从 features/chat/providers/ 迁到 core/services/grpc/ -- gRPC 连接是跨 Feature 的全局基础设施，
// 不属于某个具体 Feature（feature-first 要求跨 Feature 通信经由 core/services/）。
export 'grpc_caller_provider.dart' show grpcCallerProvider;
export 'grpc_connection_provider.dart' show grpcConnectionProvider;
export 'grpc_connection.dart' show ReconnectReason;
import 'package:nebula_flutter/core/services/grpc/grpc_connection_provider.dart';

/// 连接状态 Provider（bool：true=已连接）。
///
/// 直接 watch [grpcConnectionProvider]（Phase 23 Plan-5: 原 Engine 层 Provider 已删除，
/// GrpcConnection 直接暴露 onConnectionStateChanged）。
final connectionStatusProvider = StreamProvider<bool>((ref) {
  final connection = ref.watch(grpcConnectionProvider);
  return connection.onConnectionStateChanged;
});

/// 详细连接状态事件 Provider（含 'connected' / 'disconnected' / 'error' / 'fatal'）。
///
/// 透传 [grpcConnectionProvider].onConnectionEvent 原始流，供
/// [ConnectionStatusPill] 做连接态转换（connecting/connected/disconnected/fatal 等）。
/// 注意：连接/鉴权提示已由 Pill 统一呈现，不再弹 SnackBar。
///
/// 直接 watch [grpcConnectionProvider]（Phase 23 Plan-5: 原 Engine 层 Provider 已删除）。
final connectionEventProvider = StreamProvider<ConnectionStateEvent>((ref) {
  final connection = ref.watch(grpcConnectionProvider);
  return connection.onConnectionEvent;
});

/// 鉴权层原始事件流 Provider（[ConnectionEvent]，含 [FailedAuth] 等 13 子类）。
///
/// 透传 [connectionHealthMonitorProvider].events 原始流——**不做过滤**，筛选由
/// 消费者负责（[ConnectionStatusPill] 端用 `if (next.value is FailedAuth)` 取鉴权失败态）。
/// 供连接状态方块统一呈现「身份验证失败」态——替代原先 [ConnectionGuardService] 弹出的
/// [TopNotification] toast，避免多个通知叠加。UI 端 watch 本 Provider 后自行过滤，
/// 不直接依赖 monitor 具体类。
final connectionAuthEventProvider = StreamProvider<ConnectionEvent>((ref) {
  return ref.watch(connectionHealthMonitorProvider).events;
});

/// 连接状态 Notifier（Riverpod 3.x）。
///
/// 从 [connectionStatusProvider]（GrpcConnection.onConnectionStateChanged）自动
/// 同步连接状态，确保与连接层一致。
/// 额外暴露 [onServerDisconnected] 供系统级推送事件处理使用。
class ConnectionNotifier extends Notifier<bool> {
  @override
  bool build() {
    // 自动跟随连接层状态流，消除双状态源不一致风险
    ref.listen(connectionStatusProvider, (_, next) {
      state = next.value ?? false;
    });
    return false;
  }

  /// 服务端推送 DISCONNECT 时调用：将连接态标记为 false。
  void onServerDisconnected() {
    state = false;
  }

  /// 显式标记已连接（供业务侧在确认登录成功后调用）。
  void markConnected() {
    state = true;
  }
}

/// [ConnectionNotifier] 的 Provider 入口。
final connectionNotifierProvider = NotifierProvider<ConnectionNotifier, bool>(
  ConnectionNotifier.new,
);
