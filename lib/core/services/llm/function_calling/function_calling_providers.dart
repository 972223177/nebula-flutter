/// Function Calling 模块 Riverpod 接线（Phase 10）。
///
/// 组合根：grpcCodecProvider -> externalQueryRepositoryProvider ->
/// nebulaServiceRegistryProvider（-> NebulaService）/ toolSelectorProvider。
/// 对齐 `external_query_providers.dart` 组合根模式。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart'
    show
        externalQueryRepositoryProvider,
        externalQueryMiddlewareProvider,
        externalQueryRouterProvider;
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show activeLlmRuntimeProvider;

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

/// NebulaToolProvider Provider（工具执行编排：查服务->Approval->Router->callService）。
///
/// 依赖 [nebulaServiceRegistryProvider]（动态发现）+ [approvalManagerProvider]
/// （三层审批）+ [externalQueryRepositoryProvider]（strict callService）+
/// [externalQueryMiddlewareProvider]（缓存/限流/超时/取消保护）+
/// [externalQueryRouterProvider]（Provider 路由/选择）。
final nebulaToolProviderProvider = Provider<NebulaToolProvider>(
  (ref) => NebulaToolProvider(
    registry: ref.watch(nebulaServiceRegistryProvider),
    approval: ref.watch(approvalManagerProvider),
    repo: ref.watch(externalQueryRepositoryProvider),
    middleware: ref.watch(externalQueryMiddlewareProvider),
    router: ref.watch(externalQueryRouterProvider),
  ),
);

/// LLMToolAdapter Provider（按当前 runtime 分派三实现）。
///
/// 须为 FutureProvider：依赖 [activeLlmRuntimeProvider]（`FutureProvider<LlmRuntime>`），
/// await 解析出 runtime 后经 [LLMToolAdapter.forProvider] 分派。runtime 未就绪 /
/// 为占位 _PlaceholderCloudRuntime 时回落 [LocalToolAdapter]（保守，prompt+GBNF）。
final llmToolAdapterProvider = FutureProvider<LLMToolAdapter>((ref) async {
  try {
    final runtime = await ref.watch(activeLlmRuntimeProvider.future);
    return LLMToolAdapter.forProvider(runtime);
  } catch (_) {
    // 占位 runtime / 未就绪 -> 保守回落 Local（D3）
    return const LocalToolAdapter();
  }
});
