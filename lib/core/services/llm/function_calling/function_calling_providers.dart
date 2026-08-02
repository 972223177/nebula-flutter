/// Function Calling 模块 Riverpod 接线（Phase 10）。
///
/// 组合根：grpcCodecProvider → externalQueryRepositoryProvider →
/// nebulaServiceRegistryProvider（→ NebulaService）/ toolSelectorProvider。
/// 对齐 `external_query_providers.dart` 组合根模式。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart'
    show externalQueryRepositoryProvider;
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';

/// NebulaServiceRegistry Provider（动态发现 + 5min TTL 缓存）。
///
/// 依赖 [externalQueryRepositoryProvider]（strict listServices）。服务列表无用户
/// 维度，无需 identity 隔离；注册表为进程内单例（每次 refresh 更新缓存）。
final nebulaServiceRegistryProvider = Provider<NebulaServiceRegistry>(
  (ref) => NebulaServiceRegistry(ref.watch(externalQueryRepositoryProvider)),
);

/// ToolSelector Provider（默认 [KeywordToolSelector]）。
///
/// 服务多时按用户意图选 top-K 工具注入 LLM（AI-SPEC §4b context 保护）。
final toolSelectorProvider = Provider<ToolSelector>(
  (ref) => const KeywordToolSelector(),
);
