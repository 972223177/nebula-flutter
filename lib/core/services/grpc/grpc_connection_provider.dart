import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/auth/providers/auth_provider.dart';
import 'grpc_connection.dart';

/// gRPC 连接层单例 Provider（Phase 23 ENGINE-SPLIT — Plan-1, D-10 步骤 1a）。
///
/// 暴露 [GrpcConnection] 单例，注入 token 读取回调（= TokenManager.getToken()）。
/// 与原 Engine 层 Provider 同样在构造时即注入 token 回调，早于 [GrpcConnection.connect]，
/// 确保首连 [ConnectCommand] 握手即携带凭证。
///
/// ## D-08 两层各持 getToken callback
/// Connection 持独立的 getToken 回调,与 Caller 层互不影响。
///
/// ## D-17 单向依赖
/// Connection 不感知 Caller / Engine 存在;本 Provider 仅暴露 Connection 引用。
///
/// ## D-18 反向构造顺序 dispose (Riverpod 隐式保证)
/// 后构造的 Provider 先 dispose;Caller (Plan-2) watch 本 Provider 构造顺序晚于本 Provider,
/// 故 dispose 顺序自动反向。
///
/// 触发时机补充：本 Provider 非 autoDispose（构造未传 isAutoDispose，默认 false），
/// 运行期不会因无人 watch 而自动销毁，也不存在 invalidate/refresh/overrideWith 路径
/// （已核查全仓库 0 命中）。故 `ref.onDispose(() => connection.dispose())` 注册的回调
/// 仅在**整个 ProviderContainer 销毁（App 退出）时触发一次**，由 Riverpod 隐式保证
/// Caller 先于 Connection dispose —— 这正满足 grpc_caller.dart 「Caller 自身不调
/// _connection.dispose()，交由 Connection 自己的 onDispose 处理」的约定。
final grpcConnectionProvider = Provider<GrpcConnection>((ref) {
  final connection = GrpcConnection(
    getToken: () => ref.read(tokenManagerProvider).getToken(),
  );
  ref.onDispose(() => connection.dispose());
  return connection;
});