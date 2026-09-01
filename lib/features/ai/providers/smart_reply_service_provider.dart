import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';
import 'package:nebula_flutter/features/ai/providers/output_filter_provider.dart';

// 2026-08-15：approvalManagerProvider 已下沉 core（依赖全 core，被 core 工具编排
// 跨层复用），re-export 使既有 feature 消费方无需逐个改。
export 'package:nebula_flutter/core/services/llm/approval/approval_manager_provider.dart'
    show approvalManagerProvider;

/// 智能回复服务 Provider（09-06 SVC-02）。
///
/// 经 [activeLlmRuntimeProvider] 解析当前激活 runtime（本地/云端）后构造
/// [SmartReplyService]，实现「切云端即走云端推理」的接线闭环。
/// [OutputFilter]（后处理）同步注入。FutureProvider 因 runtime 异步解析。
///
/// v14 对齐 aiassistant（根治「卡模型加载中无输出」）：不再裸
/// `await activeLlmRuntimeProvider.future`——runtime 未就绪/解析挂起
/// （异常态/平台通道无响应）时该 future 永不 resolve 会永久挂起，面板停在
/// 加载态。改经 [resolveActiveRuntime] 有界等待 + 本地回落；`ref.watch`
/// 保持对 runtime 变更的响应（云端切换仍重建 service）。
final smartReplyServiceProvider = FutureProvider<SmartReplyService>((ref) async {
  // 订阅 runtime 状态：未就绪→就绪 / 云端切换时本 provider 重建。
  ref.watch(activeLlmRuntimeProvider);
  final runtime = await resolveActiveRuntime(ref);
  final filter = ref.watch(outputFilterProvider);
  return SmartReplyService(runtime, filter);
});

/// Skill 注册表 Provider（Phase 1b）。
///
/// 注册 [PolishSkill]，供 Notifier 注入真实 [SkillContext] 后执行（生产执行不走
/// [InMemorySkillRegistry.call]，因其硬编码 noop context；改为 Notifier 构造
/// 真实 [SkillContext] 后直接 [Skill.execute]）。
///
/// **进程级单例（动态化铺垫）**：AI 助手 / SmartReply / ManifestSkillRegistry
/// 共享同一实例——manifest 动态 skill 注册进本 registry 后，Agent / Executor
/// 零改动即可调用。Riverpod 3.x 中普通 Provider 默认即 keepAlive 语义（非
/// autoDispose），notifier 重建（invalidate）时 registry 不被 dispose，避免
/// 重复注册与闭包残留。
final skillRegistryProvider = Provider<SkillRegistry>((ref) {
  final r = InMemorySkillRegistry();
  r.register(PolishSkill(outputFilter: ref.watch(outputFilterProvider)));
  return r;
});
