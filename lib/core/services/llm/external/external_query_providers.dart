/// 外部查询模块 Riverpod 接线（EXTERNAL-01）。
///
/// 组合根：grpcCodecProvider -> externalQueryRepositoryProvider ->
/// NebulaExternalQueryProvider -> Middleware/Registry/Router。
/// 对齐 `grpc_codec_provider.dart:15` 模式。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_middleware.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_registry.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_router.dart';
import 'package:nebula_flutter/core/services/llm/external/nebula_external_query_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show authStatusProvider, tokenManagerProvider;

/// ExternalQueryRepository Provider（strict callService/listServices 入口）。
final externalQueryRepositoryProvider = Provider<ExternalQueryRepository>(
  (ref) => ExternalQueryRepository(ref.watch(grpcCodecProvider)),
);

/// ExternalQueryProvider（唯一默认：NebulaExternalQueryProvider）。
final externalQueryProvider = Provider<ExternalQueryProvider>(
  (ref) => NebulaExternalQueryProvider(ref.watch(externalQueryRepositoryProvider)),
);

/// ExternalQueryMiddleware Provider（缓存+限流+超时+取消，包裹外部查询 Provider）。
///
/// WR-02 + WR-07：注入当前用户身份 `identity`，使缓存/限流 key 跨用户隔离
/// （T-09-02 防跨用户缓存投毒）。未登录（null）时用空串兜底（单用户不隔离）。
/// WR-07：`ref.watch(authStatusProvider)` 建立对登录态的依赖，**账号切换（同进程
/// 登出/换号）时 Provider 重建**，重建时重新读取新账号的 userId 作为 identity，
/// 避免旧账号缓存/限流配额泄漏给新账号。identity 不从构造期一次性固化。
final externalQueryMiddlewareProvider = Provider<ExternalQueryMiddleware>(
  (ref) {
    // WR-07：watch 登录态，登录态变化（登出/切换账号）时重建本 Provider。
    // 重建后下方 ref.read(tokenManagerProvider).getCurrentUserId() 读取的是新账号。
    ref.watch(authStatusProvider);
    return ExternalQueryMiddleware(
      ref.watch(externalQueryProvider),
      identity:
          ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '',
    );
  },
);

/// ExternalQueryProviderRegistry Provider（默认仅注册 nebula）。
///
/// 进程内单例，注册 nebula 默认 Provider。为 [externalQueryRouterProvider]
/// 提供注册表查询能力。customDirect 预留（D-08：custom 不注册）。
final externalQueryProviderRegistryProvider =
    Provider<ExternalQueryProviderRegistry>((ref) {
  final registry = ExternalQueryProviderRegistry();
  registry.registerDefault(ref.watch(externalQueryProvider));
  return registry;
});

/// ExternalQueryRouter Provider（按 serviceId/category 路由到 Provider）。
///
/// 为 [NebulaToolProvider] 提供 Provider 选择能力：当前单一 nebula Provider
/// 总是命中；未来引入 customDirect 时在此扩展 `supportsService` 能力位。
/// 路由逻辑收敛于此，调用方（NebulaToolProvider）无需关心 Provider 选择。
final externalQueryRouterProvider = Provider<ExternalQueryRouter>(
  (ref) => ExternalQueryRouter(ref.watch(externalQueryProviderRegistryProvider)),
);
