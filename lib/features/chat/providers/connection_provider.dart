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
