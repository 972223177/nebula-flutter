import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/llm/approval/approval_manager.dart';
import '../../../../core/services/llm/core/skill_registry.dart';
import '../../../../core/services/llm/llm_providers.dart';
import '../data/output_filter.dart';
import '../data/smart_reply_service.dart';
import '../skill/polish_skill.dart';
import 'output_filter_provider.dart';

/// 智能回复服务 Provider（09-06 SVC-02）。
///
/// keepAlive 单例；注入 [ModelManager]（chat 槽推理）+ [OutputFilter]（后处理）。
final smartReplyServiceProvider = Provider<SmartReplyService>((ref) {
  final svc = SmartReplyService(
    ref.watch(modelManagerProvider),
    ref.watch(outputFilterProvider),
  );
  ref.onDispose(() {});
  return svc;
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
/// TODO(phase4-followup): [ApprovalPreferences.globalMode] == trustAll（设置页
/// 「完全信任所有」）当前仅持久化并在设置页展示，尚未接入本 Provider 的
/// [ApprovalManager.trustAll] 分支，故该全局开关在运行期审批流程中暂不产生免审
/// 效果（per-skill 信任不受影响，正常生效）。如需该开关真正免审，构造时改为
/// `ApprovalManager(ref: ref, trustAll: ref.watch(approvalPreferencesProvider).globalMode == ApprovalGlobalMode.trustAll)`。
/// 注：此为 Phase 4 各 plan 明确未覆盖的功能缺口，非代码-vs-plan 漂移。
final approvalManagerProvider = Provider<ApprovalManager>((ref) {
  return ApprovalManager(ref: ref);
});
