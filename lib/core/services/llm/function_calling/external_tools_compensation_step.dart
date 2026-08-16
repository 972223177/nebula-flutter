/// 断连补偿步骤：外部服务工具列表 hash 验证 + 条件刷新。
///
/// 登录/重连时已填充 tools_version_hash（store）。本步骤在断连恢复后
/// （`ReconnectSuccessEvent`）**比对 server hash 与 registry 缓存 hash**：
/// - **一致**（服务端未发版，常见情况）→ 直接命中缓存，**不拉取**，补偿阶段
///   少一次 `external/tools/list` gRPC 调用；
/// - **不一致**（服务端发版 / 无缓存）→ 拉取一次最新工具列表并持久化。
///
/// 使后续推理时 [NebulaServiceRegistry.getServices] 直接命中缓存、零拉取。
///
/// 位于 `core/services/llm/`（与 [NebulaServiceRegistry] 同层），不依赖 feature，
/// 符合 core 单向依赖铁律。实现为 const 构造（通过 `ctx.container.read` 访问
/// provider），可并入 `compensationStepsProvider` 的 const 列表。
library;

import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/function_calling_providers.dart';

/// 断连补偿步骤：外部服务工具列表 hash 验证 + 条件刷新。
class ExternalToolsRefreshStep implements CompensationStep {
  const ExternalToolsRefreshStep();

  @override
  String get name => 'external/tools/refresh';

  @override
  Future<void> execute(CompensationContext ctx) async {
    final registry = ctx.container.read(nebulaServiceRegistryProvider);
    // 内部按 server hash 匹配判定：一致（缓存已最新）直接返回缓存不拉取；
    // 不一致（发版/无缓存）才 refresh 并持久化（onToolsRefreshed 写回 store）。
    // 失败由补偿框架统一 catch（记入 ctx.errors，不中断后续步骤）。
    await registry.getServices();
  }
}

