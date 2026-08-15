import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/auth/token_manager_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection_provider.dart';

/// gRPC 分发层单例 Provider（Phase 23 ENGINE-SPLIT — Plan-2, D-10 步骤 1b）。
///
/// 暴露 [GrpcCaller] 单例,持有自己的 [PendingPool] + sendBuffer + _subscribers +
/// 3 inbound controller。注入 token 读取回调(=`() => TokenManager.getToken()`)。
///
/// ## D-08 两层各持 getToken callback
/// Caller 持独立的 getToken 回调,与 Connection / Engine 层互不影响。
///
/// ## D-17 单向依赖 (Caller → Connection)
/// `ref.watch(grpcConnectionProvider)` 保证 Caller 构造时 Connection 已构造;
/// Connection 不感知 Caller 存在 — 本 Provider 通过单向 watch 建立依赖。
///
/// ## D-18 Riverpod 反向构造顺序 dispose (隐式保证)
/// 后构造的 Provider 先 dispose。Caller (本 Provider) watch Connection Provider,
/// 故构造顺序: Connection 先 → Caller 后;dispose 顺序自动反向:
/// Caller 先 dispose → Connection 后 dispose。
final grpcCallerProvider = Provider<GrpcCaller>((ref) {
  final connection = ref.watch(grpcConnectionProvider);
  final caller = GrpcCaller(
    connection: connection,
    getToken: () => ref.read(tokenManagerProvider).getToken(),
  );
  ref.onDispose(() => caller.dispose());
  return caller;
});