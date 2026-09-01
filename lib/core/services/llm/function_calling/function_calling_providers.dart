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
import 'package:nebula_flutter/core/services/llm/tools_version_hash_store.dart';

/// NebulaServiceRegistry Provider（动态发现 + 登录 hash 驱动缓存）。
///
/// 依赖 [externalQueryRepositoryProvider]（strict listTools）。服务列表无用户
/// 维度，无需 identity 隔离；注册表为进程内单例（每次 refresh 更新缓存）。
///
/// **工具列表缓存改造（2026-08-16）**：从 [toolsVersionHashStoreProvider] 读取
/// 登录下发的工具清单版本哈希注入 registry——hash 匹配则推理前直接用缓存、
/// 不再调用 `external/tools/list`；hash 变化（服务端发版后重登）则主动刷新。
///
/// **工具列表持久化**：app 启动时从 [ToolsVersionHashStore] 恢复上次拉取的
/// [ListToolsResult]（[NebulaServiceRegistry.restoreFromToolsResult]），使「首次
/// 拉取」仅在首次安装 / 清缓存时发生，重启后首次推理也命中缓存；registry
/// 刷新成功后经 [NebulaServiceRegistry.onToolsRefreshed] 写回 store 持久化。
final nebulaServiceRegistryProvider = Provider<NebulaServiceRegistry>((ref) {
  final registry = NebulaServiceRegistry(ref.watch(externalQueryRepositoryProvider));
  final store = ref.watch(toolsVersionHashStoreProvider.notifier);
  // 启动时恢复持久化的工具列表缓存。
  final restored = store.restoreToolsResult();
  if (restored != null) registry.restoreFromToolsResult(restored);
  registry.setServerVersionHash(ref.watch(toolsVersionHashStoreProvider));
  // 刷新成功后写回持久化（供重启恢复）。
  registry.onToolsRefreshed = store.saveToolsResult;
  // 登录/重连后 hash 变化 → 同步给 registry（hash 变化时 registry 内部主动
  // 刷新一次缓存；相同则保持缓存，推理前零 tools/list 调用）。
  ref.listen<String?>(toolsVersionHashStoreProvider, (prev, next) {
    if (prev != next) registry.setServerVersionHash(next);
  });
  return registry;
});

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
    // v14 防挂起：runtime future 未就绪（异常态/平台通道无响应）时永不
    // resolve，裸 await 会让 AgentHub 工具调用链卡死（无输出）。有界超时后
    // 走既有 catch 回落 LocalToolAdapter（保守，prompt+GBNF）。
    final runtime = await ref
        .watch(activeLlmRuntimeProvider.future)
        .timeout(const Duration(seconds: 5));
    return LLMToolAdapter.forProvider(runtime);
  } catch (_) {
    // 占位 runtime / 未就绪 / 超时 -> 保守回落 Local（D3）
    return const LocalToolAdapter();
  }
});
