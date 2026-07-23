import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/grpc_engine.dart';
import '../../../core/services/grpc/grpc_isolate_event.dart';
import '../../auth/providers/auth_provider.dart';

// 重新导出新 Provider，让上游模块可以继续只 import 当前文件即可拿到 grpcConnectionProvider / grpcCallerProvider。
export '../../../core/services/grpc/grpc_caller_provider.dart'
    show grpcCallerProvider;
export '../../../core/services/grpc/grpc_connection_provider.dart'
    show grpcConnectionProvider;

/// GrpcEngine 单例 Provider（Phase 23 ENGINE-SPLIT — Plan-2 阶段仍保留 facade）。
//
// token 读取源在构造时即注入（= `() => TokenManager.getToken()` 回调），
// 早于 [GrpcEngine.connect]，确保首连 ConnectCommand 握手即携带凭证，
// 不再依赖 [grpcCodecProvider] 的副作用时机。
//
// Plan-2 阶段 facade 仍存在; Plan-6 阶段删除。
final grpcEngineProvider = Provider<GrpcEngine>((ref) {
  final engine = GrpcEngine(
    getToken: () => ref.read(tokenManagerProvider).getToken(),
  );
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
/// 从 [connectionStatusProvider]（GrpcEngine.onConnectionStateChanged）自动
/// 同步连接状态，确保与引擎层一致。
/// 额外暴露 [onServerDisconnected] 供系统级推送事件处理使用。
class ConnectionNotifier extends Notifier<bool> {
  @override
  bool build() {
    // 自动跟随引擎层连接状态流，消除双状态源不一致风险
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
