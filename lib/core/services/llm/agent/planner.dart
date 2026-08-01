/// DefaultAgent：Agent 薄壳初版实现（AGENT-01 / AGENT-02）。
///
/// 执行流程（Plan/Dispatch/Aggregate）：
/// 1. [ThinkingEvent] 发出规划思考；
/// 2. 经 [RoutingStrategy.route] 解析意图为 [SkillCandidate] 计划；
/// 3. 空计划 → [DoneEvent(const AgentEmpty())] 直接返回（C1：未知意图安全 no-op，
///    不抛 [UnsupportedError]）；
/// 4. 否则遍历计划执行（经 [Executor]），聚合为 [DoneEvent(AgentSuccess)]。
///
/// 落地与收口状态（设计意图非 bug）：
/// - ✅ Approval（[ApprovalManager] 已注入，决策经 [Executor] 落地，非缺失项）；
/// - ✅ Tracer 实质逻辑（Phase 5 [AgentTracer] 经构造注入，透传至 [SkillContext]）；
/// - ⏳ 持久化（Phase 7 接 [AssistantSession]）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/executor.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';

/// [LocalLlmResourceManager] 空占位（core 层无 noop 工厂，本层自建兜底）。
///
/// 真实覆写全部公开方法为 no-op，保证 [DefaultAgent] 构造 [SkillContext] 时无需
/// 真实资源管理器，且将来被调用时不会抛 [NoSuchMethodError]（F-2-03 修复）。
/// 真实 Agent 运行由 [AgentHub] 注入完整管理器（见 [AgentHub]）。
final class FakeLocalLlmResourceManager implements LocalLlmResourceManager {
  const FakeLocalLlmResourceManager();

  @override
  bool get isChatLoaded => false;

  @override
  bool get isEmbeddingLoaded => false;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {}

  @override
  Future<void> ensureEmbeddingLoaded(ModelInfo model) async {}

  @override
  void releaseEmbedding() {}

  @override
  Future<void> dispose() async {}
}

/// Agent 默认实现（薄壳：Plan/Dispatch/Aggregate）。
class DefaultAgent implements Agent {
  final SkillRegistry _registry;
  final LlmRuntime _runtime;
  final RoutingStrategy _strategy;

  /// Phase 4：审批管理器，透传给 [Executor] 做每步 Skill 调用前决策。
  final ApprovalManager approval;

  // Phase 3（T-A1）：透传真实资源/工具/模型。为 null 时回落 core 内 placeholder，
  // 保持「无 injected 依赖也能构造」的向后兼容（Phase 2 单测不传这些也能跑）。
  final LocalLlmResourceManager? _resources;
  final ToolRuntime? _tools;
  final ModelInfo? _chatModel;

  /// Phase 5（W4 fix）：执行轨迹追踪器。为 null 时回落 noop（保持向后兼容）。
  /// AgentHub 构造时注入真实 tracer，使 SkillContext.tracer 非空操作。
  final AgentTracer? _tracer;

  @override
  final String name;
  @override
  final AgentSpec spec;

  DefaultAgent({
    required this._registry,
    required this._runtime,
    required this._strategy,
    required this.approval,
    this._resources,
    this._tools,
    this._chatModel,
    this._tracer,
    this.name = 'default',
    AgentSpec? spec,
  })  : spec =
           spec ??
           AgentSpec(name: name, version: '1.0.0', description: 'Agent 薄壳初版');

  @override
  Stream<AgentEvent> run(AgentInput input, {CancellationToken? cancel}) async* {
    final token = cancel ?? const CancellationToken.noop();

    // Phase 3（T-A1）：优先用注入的真实依赖；未注入则回落占位实现。
    final ctx = SkillContext(
      llm: _runtime,
      tools: _tools ?? const ToolRuntime.noop(),
      resources: _resources ?? const FakeLocalLlmResourceManager(),
      skills: _registry,
      tracer: _tracer ?? const AgentTracer.noop(),
      cancel: token,
      chatModel: _chatModel,
    );

    yield const ThinkingEvent('routing...');

    try {
      // F-2-02：route 前检查取消，避免已取消时仍触发 LlmPlanner 推理。
      token.throwIfCanceled();

      final plan = await _strategy.route(input, ctx);

      // C1：空计划安全 no-op，绝不抛 UnsupportedError。
      if (plan.isEmpty) {
        yield const DoneEvent(AgentEmpty());
        return;
      }

      final results = <SkillResult>[];
      final executor = Executor(approval: approval);
      await for (final e in executor.execute(
        plan,
        ctx,
        token: token,
        inputParams: input.params,
      )) {
        yield e;
        if (e is SkillResultEvent) results.add(e.result);
      }

      yield DoneEvent(AgentSuccess(results));
    } catch (e) {
      // D-10：取消是正常终止流程，不是错误。token.isCanceled 时静默终止流，
      // 不产出 ErrorEvent（避免 Notifier 的 onError 被触发）。
      if (token.isCanceled) return;
      // 真实错误 -> 产出 ErrorEvent（让消费者 switch 处理，而非 stream onError）
      yield ErrorEvent(e.toString(), e);
    }
  }
}
