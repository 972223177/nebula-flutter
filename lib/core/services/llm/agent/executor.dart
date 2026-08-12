/// 串行执行器初版（AGENT-02）。
///
/// 逐个执行 [SkillCandidate]：发 [SkillStartEvent] → 执行 → 发 [SkillResultEvent]。
/// [CancellationToken] 全程透传，中途取消即停（异常传播，不吞）。聚合结果由调用方
/// 包装为 [DoneEvent]。本执行器仅负责"执行 + 事件发射"，规划由 [RoutingStrategy] 负责。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/skill_candidate.dart';

/// 串行执行器：按序执行候选计划并产出事件流。
///
/// [approval] 在每步 Skill 调用前做审批决策（Phase 4）；被拒绝则该步短路，
/// 不执行 Skill（不触发 LLM/网络），仅产出拒绝事件并进入下一步。
class Executor {
  /// 审批管理器（构造注入，便于测试传自动批准 / 拒绝 Fake）。
  final ApprovalManager approval;

  Executor({required this.approval});

  /// 执行 [plan]，逐个 [SkillCandidate] 产出 [SkillStartEvent]/[SkillResultEvent]。
  ///
  /// [ctx] 执行上下文；[token] 取消令牌（透传，中途取消抛异常由调用方处理，不吞）。
  /// [inputParams] 原始意图参数，作为 Skill 入参兜底（[SkillCandidate.args] 优先）。
  Stream<AgentEvent> execute(
    List<SkillCandidate> plan,
    SkillContext ctx, {
    required CancellationToken token,
    required Map<String, dynamic> inputParams,
  }) async* {
    for (final c in plan) {
      // 取消透传：占位 noop token 恒成立；真实 token 取消时抛异常（上浮，不吞）。
      token.throwIfCanceled();
      final args = c.args ?? inputParams;
      // 7.5c：审批拦截 + Tracer 打点（approve.start/granted/rejected）。
      // SkillStartEvent 移到审批通过后，使 Notifier 的 onApproved 时机正确
      //（审批后、executeStream 前；拒绝时不触发 onApproved，旧 assistant 不误删）。
      ctx.tracer.trace('${c.skill.name}.approve.start');
      final decision = await approval.request(SkillCall(c.skill, args));
      if (!decision.approved) {
        ctx.tracer.trace('${c.skill.name}.approve.rejected');
        yield SkillResultEvent(c.skill.name, const SkillFailure('用户拒绝'));
        continue;
      }
      ctx.tracer.trace('${c.skill.name}.approve.granted');
      yield SkillStartEvent(c.skill.name, args);
      // Phase A 统一就绪（2026-08-12）：每个 Skill 推理前经 SkillContext.ensureReady
      // 确保模型就绪——本地→LocalLlmResourceManager.ensureChatLoaded（幂等），云端
      // →noop。失败（未配置模型 / 本地加载失败）转 SkillFailure，不中断 plan 后续
      // 步骤。业务 Skill 无需再判断 isLocal / 触碰 resources / chatModel。
      try {
        await ctx.ensureReady();
      } catch (e) {
        ctx.tracer.trace('${c.skill.name}.ensureReady.failed');
        yield SkillResultEvent(c.skill.name, SkillFailure('推理就绪失败: $e'));
        continue;
      }
      // 7.5a：流式 Skill 走 executeStream，逐 token 转发 TokenEvent；
      // 非流式 Skill 走原 execute 路径，行为不变。
      if (c.skill.isStreaming) {
        await for (final event in c.skill.executeStream(SkillInput(args), ctx)) {
          token.throwIfCanceled();
          switch (event) {
            case SkillTokenEvent(:final chunk):
              yield TokenEvent(chunk);
            case SkillDoneEvent(:final result):
              yield SkillResultEvent(c.skill.name, result);
          }
        }
      } else {
        final result = await c.skill.execute(SkillInput(args), ctx);
        yield SkillResultEvent(c.skill.name, result);
      }
    }
  }
}
