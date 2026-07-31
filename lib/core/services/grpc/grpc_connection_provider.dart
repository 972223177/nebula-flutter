import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';

/// gRPC 连接层单例 Provider（Phase 23 ENGINE-SPLIT — Plan-1, D-10 步骤 1a）。
///
/// 暴露 [GrpcConnection] 单例。**Connection 层不持有 token**：鉴权粒度是 per-request，
/// token 仅由业务请求经 Envelope.Request.metadata 携带（由 [GrpcCaller] 实时拉取），
/// 建连 [ConnectCommand] 的 metadata 不含 token，故构造时不注入 token 回调。
///
/// ## D-08 各层 token 职责分离
/// [GrpcCaller] 持有独立的 getToken 回调用于 per-request 鉴权；Connection 层不持 token。
/// 两层职责清晰、互不暴露内部 token 镜像。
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
  final connection = GrpcConnection();
  ref.onDispose(() => connection.dispose());
  return connection;
});