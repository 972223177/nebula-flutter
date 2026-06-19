import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/grpc_engine.dart';
import '../../../core/services/grpc/grpc_isolate_event.dart';

/// GrpcEngine 单例 Provider。
final grpcEngineProvider = Provider<GrpcEngine>((ref) {
  final engine = GrpcEngine();
  ref.onDispose(() => engine.dispose());
  return engine;
});

/// 连接状态 Provider（bool：true=已连接）。
final connectionStatusProvider = StreamProvider<bool>((ref) {
  final engine = ref.watch(grpcEngineProvider);
  return engine.onConnectionStateChanged;
});

/// 详细连接状态事件 Provider（含 'connected' / 'disconnected' / 'error' / 'fatal'）。
/// UI 层 listen 这个流来响应 fatal 等告警（弹 SnackBar 等）。
final connectionEventProvider = StreamProvider<ConnectionStateEvent>((ref) {
  final engine = ref.watch(grpcEngineProvider);
  return engine.onConnectionEvent;
});

/// 全局 SnackBar Key，供 ConnectionNotifier 之类在无 BuildContext 时弹窗。
final globalScaffoldMessengerKeyProvider = Provider<GlobalKey<ScaffoldMessengerState>>(
  (ref) => GlobalKey<ScaffoldMessengerState>(),
);

/// 连接状态 Notifier（Riverpod 3.x）。
///
/// 维护客户端视角的"是否处于连接态"标志，供 [PushEventRouter] 等在收到
/// 服务端 DISCONNECT 推送时显式标记断连（[onServerDisconnected]）。
/// UI 层仍优先 [connectionStatusProvider]（直接来自 GrpcEngine 状态流），
/// 本类作为系统级推送事件的接收点。
class ConnectionNotifier extends Notifier<bool> {
  @override
  bool build() => false;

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
