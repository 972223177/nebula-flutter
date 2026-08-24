/// 断连补偿步骤：Skill Manifest 清单 hash 验证 + 条件刷新。
///
/// 登录/重连时已填充 skills_version_hash（[SkillManifestVersionHashStore]）。
/// 本步骤在断连恢复后（`ReconnectSuccessEvent`）**比对 server hash 与 registry
/// 缓存 hash**（经 [ManifestSkillRegistry.getSkills]）：
/// - **一致**（服务端未发版，常见情况）→ 直接命中缓存，**不拉取**，补偿阶段
///   少一次 `external/skills/list` gRPC 调用；
/// - **不一致**（服务端发版 / 无缓存）→ 拉取一次最新 manifest 清单并注册进
///   skillRegistry（动态 skill 刷新），持久化。
///
/// 镜像 [ExternalToolsRefreshStep]（external/tools/refresh）——同一 hash 驱动
/// 缓存策略，保证断连恢复后动态 skill 与工具列表同步最新。
///
/// 位于 feature 层（依赖 `manifestSkillRegistryProvider`），由组合根
/// `compensationStepsProvider` 注册。const 构造（不持有 provider 引用，
/// 通过 `ctx.container.read` 访问），可并入 const 列表。
library;

import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/features/ai/providers/manifest_skill_providers.dart'
    show manifestSkillRegistryProvider;

/// 断连补偿步骤：Skill Manifest 清单 hash 验证 + 条件刷新。
class ManifestSkillsRefreshStep implements CompensationStep {
  const ManifestSkillsRefreshStep();

  @override
  String get name => 'external/skills/refresh';

  @override
  Future<void> execute(CompensationContext ctx) async {
    final registry = ctx.container.read(manifestSkillRegistryProvider);
    // 内部按 server hash 匹配判定：一致（缓存已最新）直接返回缓存不拉取；
    // 不一致（发版/无缓存）才 refresh 并注册进 skillRegistry + 持久化。
    // 失败由补偿框架统一 catch（记入 ctx.errors，不中断后续步骤）。
    await registry.getSkills();
  }
}
