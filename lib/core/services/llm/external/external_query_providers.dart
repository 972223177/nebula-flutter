/// 外部查询模块 Riverpod 接线（EXTERNAL-01）。
///
/// 组合根：grpcCodecProvider → externalQueryRepositoryProvider →
/// NebulaExternalQueryProvider → Middleware/Registry/Router。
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

/// ExternalQueryRepository Provider（strict callService/listServices 入口）。
final externalQueryRepositoryProvider = Provider<ExternalQueryRepository>(
  (ref) => ExternalQueryRepository(ref.watch(grpcCodecProvider)),
);

/// ExternalQueryProvider（唯一默认：NebulaExternalQueryProvider）。
final externalQueryProvider = Provider<ExternalQueryProvider>(
  (ref) => NebulaExternalQueryProvider(ref.watch(externalQueryRepositoryProvider)),
);

/// ExternalQueryMiddleware Provider（缓存+限流+超时+取消，包裹外部查询 Provider）。
final externalQueryMiddlewareProvider = Provider<ExternalQueryMiddleware>(
  (ref) => ExternalQueryMiddleware(ref.watch(externalQueryProvider)),
);

/// ExternalQueryProviderRegistry Provider（默认仅注册 nebula）。
final externalQueryProviderRegistryProvider = Provider<ExternalQueryProviderRegistry>(
  (ref) {
    final registry = ExternalQueryProviderRegistry();
    registry.registerDefault(ref.watch(externalQueryProvider));
    return registry;
  },
);

/// ExternalQueryRouter Provider（按 serviceId/category 路由到 Provider）。
final externalQueryRouterProvider = Provider<ExternalQueryRouter>(
  (ref) => ExternalQueryRouter(ref.watch(externalQueryProviderRegistryProvider)),
);
