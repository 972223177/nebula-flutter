/// 串行执行器初版（AGENT-02）。
///
/// 逐个执行 [SkillCandidate]：发 [SkillStartEvent] → 执行 → 发 [SkillResultEvent]。
/// [CancellationToken] 全程透传，中途取消即停（异常传播，不吞）。聚合结果由调用方
/// 包装为 [DoneEvent]。本执行器仅负责"执行 + 事件发射"，规划由 [RoutingStrategy] 负责。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import '../core/skill.dart';
import '../core/skill_context_deps.dart';
import 'agent_event.dart';
import 'skill_candidate.dart';

/// 串行执行器：按序执行候选计划并产出事件流。
class Executor {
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
      yield SkillStartEvent(c.skill.name, args);
      final result = await c.skill.execute(SkillInput(args), ctx);
      yield SkillResultEvent(c.skill.name, result);
    }
  }
}
