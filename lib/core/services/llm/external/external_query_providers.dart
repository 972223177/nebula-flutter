/// 外部查询模块 Riverpod 接线（EXTERNAL-01）。
///
/// 组合根：grpcCodecProvider → externalQueryRepositoryProvider →
/// NebulaExternalQueryProvider。对齐 `grpc_codec_provider.dart:15` 模式。
/// Middleware/Registry/Router 接线在各自任务落地后由后续补全。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/external/nebula_external_query_provider.dart';

/// ExternalQueryRepository Provider（strict callService/listServices 入口）。
final externalQueryRepositoryProvider = Provider<ExternalQueryRepository>(
  (ref) => ExternalQueryRepository(ref.watch(grpcCodecProvider)),
);

/// ExternalQueryProvider（唯一默认：NebulaExternalQueryProvider）。
final externalQueryProvider = Provider<ExternalQueryProvider>(
  (ref) => NebulaExternalQueryProvider(ref.watch(externalQueryRepositoryProvider)),
);
