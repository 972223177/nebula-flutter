/// AgentHub facade（AGENT-04）：运行时自适应选策略的统一入口。
///
/// **C1 收敛（Phase 2）**：选策略不单看 [LlmRuntime.supportsPlanning]，还须探测
/// [LlmRuntime.isPlanningImplemented]。占位态（如 Phase 6 前的 [CloudRuntime]：
/// supportsPlanning=true 但 isPlanningImplemented=false）即使声称支持规划，也强制
/// 回落 [IntentMapStrategy]，避免误调 [LlmPlannerStrategy] 时 [generate] 抛
/// [UnsupportedError] 崩溃。
///
/// 落地与收口状态（设计意图非 bug）：
/// - ✅ Approval（[ApprovalManager] 已注入，决策经 [Executor] 落地，非缺失项）；
/// - ✅ Tracer 实质逻辑（Phase 5 [AgentTracer] 经构造注入，透传至 [SkillContext]）；
/// - ⏳ 持久化（Phase 7 接 [AssistantSession]）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/planner.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';
import 'package:nebula_flutter/features/ai/skill/web_search_skill.dart';
import 'package:nebula_flutter/features/ai/skill/weather_skill.dart';

/// Agent 统一入口 facade。
class AgentHub {
  final SkillRegistry registry;
  final LlmRuntime runtime;
  final LocalLlmResourceManager resources;
  final ModelInfo? chatModel;

  /// Phase 4：审批管理器，透传给 [DefaultAgent] → [Executor] 做每步 Skill 调用前决策。
  final ApprovalManager approval;

  /// 默认意图→Skill 名映射（初版含已知意图便于测试）。
  final IntentMapStrategy intentMap;

  /// LLM 规划策略（强模型且已规划实现时使用）。
  final LlmPlannerStrategy planner;

  /// Phase 5（W4 fix）：执行轨迹追踪器，透传给 [DefaultAgent] -> [SkillContext]。
  /// 为 null 时回落 noop（保持向后兼容）。
  final AgentTracer? _tracer;

  late final Agent _agent;

  AgentHub({
    required this.registry,
    required this.runtime,
    required this.resources,
    required this.approval,
    this.chatModel,
    IntentMapStrategy? intentMap,
    MessagesDao? messages,
    ExternalQueryProvider? externalQuery,
    ToolRuntime? tools,
    this._tracer,
  })  : intentMap = intentMap ?? IntentMapStrategy(),
        planner = LlmPlannerStrategy() {
    // Phase 3（T-B1）：组合根注入 MessagesDao 时，自注册 Reply / Search 两 Skill，
    // 使其参与 IntentMap 路由（_defaultIntentMap 已含 'reply'/'search_history'）。
    if (messages != null) {
      registry.register(ReplySkill(messages: messages));
      registry.register(SearchHistorySkill(messages: messages));
    }
    // Phase 9（EXTERNAL-04/05）：组合根注入 externalQuery 时，自注册
    // WebSearch / Weather 两 Skill（_defaultIntentMap 已含 'web_search'/'weather'）。
    if (externalQuery != null) {
      registry.register(WebSearchSkill(provider: externalQuery));
      registry.register(WeatherSkill(provider: externalQuery));
    }
    _agent = DefaultAgent(
      registry: registry,
      runtime: runtime,
      strategy: _selectStrategy(),
      approval: approval,
      resources: resources,
      tools: tools ?? const ToolRuntime.noop(),
      chatModel: chatModel,
      tracer: _tracer,
    );
  }

  /// C1 选策略：弱模型/规划未实现 → IntentMap；强模型且已规划实现 → Adaptive。
  ///
  /// **CLOUD-08 capability gate（Phase 8）**：即便 runtime 声称已实现规划
  /// （`isPlanningImplemented`），若其不保证结构化输出
  /// （`supportsStructuredOutput == false`，如 Custom 弱模型忽略
  /// `response_format`），也强制回落 [IntentMapStrategy]——否则
  /// [LlmPlannerStrategy] 用 `outputSchema: planSchema` 时，`SchemaParser.parse`
  /// 对带标签的脏输出静默返回空计划，导致功能静默缺失。
  RoutingStrategy _selectStrategy() {
    // C1 兜底：supportsPlanning==true 但规划未真实实现 → 强制回落 IntentMap。
    if (!runtime.supportsPlanning) return intentMap;
    if (!runtime.isPlanningImplemented) return intentMap;
    // CLOUD-08：不保证结构化输出（Custom 弱模型）→ 不路由结构化规划。
    if (!runtime.supportsStructuredOutput) return intentMap;
    return AdaptiveRoutingStrategy(intentMap, planner);
  }

  /// 执行意图，产出 [AgentEvent] 流。
  Stream<AgentEvent> run(AgentInput input, {CancellationToken? cancel}) =>
      _agent.run(input, cancel: cancel);
}
