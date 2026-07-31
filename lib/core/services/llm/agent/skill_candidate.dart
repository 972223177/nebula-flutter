/// 路由结果载体（Phase 2 自建，Phase 1a 不存在）。
///
/// [RoutingStrategy.route] 解析意图后产出 [SkillCandidate] 列表，每个候选持有待
/// 执行的 [Skill] 实例、优先级、可选推理依据与入参覆盖。Phase 1a 的 [Skill] 无
/// `newInstance()` 工厂，故候选直接持有已注册 [Skill] 实例（经 [SkillRegistry.get]
/// 解析）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';

/// 单个 Skill 路由候选。
final class SkillCandidate {
  /// 待执行的 Skill 实例。
  final Skill skill;

  /// 优先级（数值越大越优先；默认 1.0）。
  final double priority;

  /// 可选推理依据（规划策略给出，便于可观测）。
  final String? rationale;

  /// 可选入参覆盖：非空时覆盖 [AgentInput.params] 作为 Skill 入参。
  final Map<String, dynamic>? args;

  const SkillCandidate(
    this.skill, {
    this.priority = 1.0,
    this.rationale,
    this.args,
  });

  @override
  String toString() =>
      'SkillCandidate(${skill.name}, priority: $priority, rationale: $rationale, args: $args)';
}
