import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';
import 'package:nebula_flutter/features/ai/providers/output_filter_provider.dart';

/// 智能回复服务 Provider（09-06 SVC-02）。
///
/// 经 [activeLlmRuntimeProvider] 解析当前激活 runtime（本地/云端）后构造
/// [SmartReplyService]，实现「切云端即走云端推理」的接线闭环。
/// [OutputFilter]（后处理）同步注入。FutureProvider 因 runtime 异步解析。
final smartReplyServiceProvider = FutureProvider<SmartReplyService>((ref) async {
  final runtime = await ref.watch(activeLlmRuntimeProvider.future);
  final filter = ref.watch(outputFilterProvider);
  return SmartReplyService(runtime, filter);
});

/// Skill 注册表 Provider（Phase 1b）。
///
/// 注册 [PolishSkill]，供 Notifier 注入真实 [SkillContext] 后执行（生产执行不走
/// [InMemorySkillRegistry.call]，因其硬编码 noop context；改为 Notifier 构造
/// 真实 [SkillContext] 后直接 [Skill.execute]）。keepAlive 单例避免重复注册。
final skillRegistryProvider = Provider<SkillRegistry>((ref) {
  final r = InMemorySkillRegistry();
  r.register(PolishSkill(outputFilter: ref.watch(outputFilterProvider)));
  return r;
});

/// 审批管理器 Provider（Phase 1b D，Phase 4 接 Ref 读/写偏好）。
///
/// 管理器本身无 Flutter 依赖；UI 桥接（[ApprovalDialog]）由 Notifier 在
/// [SmartReplyNotifier.build] 阶段经 `globalNavigatorKeyProvider` 注入
/// [ApprovalManager.dialogHandler]。keepAlive 单例。[ref] 注入使 Layer2
/// per-skill 信任与「永久信任」回写 [approvalPreferencesProvider] 生效。
///
/// [WR-01]：全局「信任全部」模式由 [approvalPreferencesProvider] 持久化，此处经
/// `ref.watch` 读取 globalMode 并传入 [ApprovalManager.trustAll]，使设置页开关真正
/// 生效（切换 globalMode 会重建 Manager、清空内存缓存，符合预期）。
final approvalManagerProvider = Provider<ApprovalManager>((ref) {
  final prefs = ref.watch(approvalPreferencesProvider);
  return ApprovalManager(
    ref: ref,
    trustAll: prefs.globalMode == ApprovalGlobalMode.trustAll,
  );
});
