import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/grpc_engine.dart';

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
