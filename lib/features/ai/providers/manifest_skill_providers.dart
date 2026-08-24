/// Manifest Skill 动态化接线（组合根，Skill 动态化 §三/§七）。
///
/// 挂载 [ManifestSkillRegistry]（core）并把远程下发的 [ManifestSkill] 注册进
/// 既有 [SkillRegistry]（`skillRegistryProvider`）——Agent / Executor 零改动即可
/// 调用动态 skill。依赖注入：
/// - gateway：`externalQueryRepositoryProvider`（strict external/skills/list）；
/// - registry：`skillRegistryProvider`（既有 SkillRegistry，含代码版 PolishSkill，
///   动态 polish manifest 会**同名覆盖**它，实现 M1「替换 PolishSkill」目标）；
/// - outputFilter：[OutputFilterPortAdapter] 适配 feature 层 OutputFilter。
///
/// **skills_version_hash 驱动**（镜像 tools_version_hash）：
/// - 登录/注册/token 重连后 `AuthRepository.onSkillsVersionHash` 写
///   [SkillManifestVersionHashStore]，本 provider `ref.listen` 感知 hash 变化，
///   变化时调 [ManifestSkillRegistry.setServerVersionHash]（内部主动刷新一次）；
/// - app 启动恢复持久化 [ListSkillManifestsResult]，hash 匹配则直接用缓存，
///   不再调 external/skills/list。
///
/// 本文件在 feature 层（依赖 `skillRegistryProvider`），core 单向依赖铁律要求
/// 组合根（可依赖 feature）或 feature 层承担挂载。
library;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart'
    show externalQueryRepositoryProvider;
import 'package:nebula_flutter/core/services/llm/manifest/manifest_skill.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest_version_hash_store.dart';
import 'package:nebula_flutter/features/ai/providers/manifest_react_loop_provider.dart'
    show manifestReactLoopPortProvider;
import 'package:nebula_flutter/features/ai/providers/output_filter_port_adapter.dart';
import 'package:nebula_flutter/features/ai/providers/output_filter_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show skillRegistryProvider;

/// ManifestSkillRegistry Provider（组合根挂载，动态 Skill 发现 + 注册）。
///
/// keepAlive 单例：registry 持有已注册的动态 skill 缓存，跨 provider 复用。
final manifestSkillRegistryProvider = Provider<ManifestSkillRegistry>((ref) {
  final registry = ManifestSkillRegistry(
    ref.watch(externalQueryRepositoryProvider),
    ref.watch(skillRegistryProvider),
    outputFilter: OutputFilterPortAdapter(ref.watch(outputFilterProvider)),
    reactLoop: ref.watch(manifestReactLoopPortProvider),
  );
  final store = ref.watch(skillManifestVersionHashStoreProvider.notifier);

  // 启动时恢复持久化的 skill 清单缓存（restore 也过验签，防磁盘篡改）。
  final restored = store.restoreManifests();
  if (restored != null) {
    registry.restoreFromResult(restored);
  }
  // 注入登录/注册/重连下发的 skills_version_hash（hash 变化时 registry 内部主动
  // 刷新一次并注册；相同则保持缓存，推理前零 external/skills/list 调用）。
  registry.setServerVersionHash(ref.watch(skillManifestVersionHashStoreProvider));
  // 刷新成功后写回持久化（供重启恢复）。
  registry.onManifestsRefreshed = store.saveManifests;

  // 登录/重连后 hash 变化 → 同步给 registry。
  ref.listen<String?>(
    skillManifestVersionHashStoreProvider,
    (prev, next) {
      if (prev != next) registry.setServerVersionHash(next);
    },
  );

  // 首次挂载时确保至少尝试拉取一次（hash 为空 / 无缓存时填充），使动态 skill
  // 尽快注册进 skillRegistry；失败静默（有内置兜底 PolishSkill，不阻塞）。
  () async {
    try {
      final skills = await registry.refresh();
      if (kDebugMode) {
        // ignore: avoid_print
        print(
          '[SkillManifest] 启动拉取成功，已注册 ${skills.length} 个动态 skill: '
          '${skills.map((s) => s.name).join(", ")}',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('[SkillManifest] 启动拉取失败（静默，走代码版兜底）: $e');
      }
    }
  }();

  ref.onDispose(() {});
  return registry;
});

/// 动态 Skill 清单（当前已注册的 ManifestSkill，UI/调试用）。
///
/// 经 [ManifestSkillRegistry.getSkills] 取缓存（已拉取则直接返回，不重复 RPC）；
/// 依赖 manifest 模块的 ManifestSkill 类型。
final manifestSkillsProvider = FutureProvider<List<ManifestSkill>>((ref) {
  return ref.watch(manifestSkillRegistryProvider).getSkills();
});
