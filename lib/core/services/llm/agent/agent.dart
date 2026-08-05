/// Agent 薄壳抽象（AGENT-01）。
///
/// Agent 仅做 Plan / Dispatch / Aggregate：接收 [AgentInput]，经 [RoutingStrategy]
/// 解析出 Skill 计划，逐个执行并聚合为 [AgentEvent] 流。不含任何业务 Skill 逻辑。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/routing_strategy.dart';

/// Agent 聚合结果（供 [DoneEvent] 携带）。
///
/// 三种终态：成功（含按序执行结果）/ 失败 / 空计划安全态。
sealed class AgentResult {
  const AgentResult();
}

/// 成功结果：携带按序执行的 [SkillResult] 列表。
final class AgentSuccess extends AgentResult {
  /// 各 Skill 执行结果（按执行序）。
  final List<SkillResult> steps;

  const AgentSuccess(this.steps);
}

/// 失败结果：携带错误描述与可选底层异常。
final class AgentFailure extends AgentResult {
  /// 错误描述。
  final String error;

  /// 底层异常（可为 null）。
  final Object? cause;

  const AgentFailure(this.error, [this.cause]);
}

/// 空计划安全态：意图无法解析为任何 Skill（未知意图），无副作用、不抛异常。
///
/// C1 设计意图：未知意图返回空计划是合法 no-op，而非 [UnsupportedError]。
final class AgentEmpty extends AgentResult {
  const AgentEmpty();
}

/// Agent 能力描述（prompt + 输入契约 + 工具名）。
///
/// 预留元数据载体；`supportedIntents` 等字段当前未被消费（Agent 路由经
/// [RoutingStrategy] 完成，不读 AgentSpec）。保留形态供未来能力发现使用。
final class AgentSpec {
  /// Agent 名。
  final String name;

  /// 版本。
  final String version;

  /// 一句话能力描述。
  final String description;

  /// 支持的意图名列表（供能力发现）。
  final List<String> supportedIntents;

  const AgentSpec({
    required this.name,
    required this.version,
    required this.description,
    this.supportedIntents = const [],
  });
}

/// Agent 抽象：将意图解析为 Skill 计划并执行的薄壳。
abstract class Agent {
  /// Agent 名。
  String get name;

  /// 能力描述。
  AgentSpec get spec;

  /// 执行意图，产出事件流。
  ///
  /// [input] 意图与参数；[cancel] 可选取消令牌（透传至执行层，取消即停）。
  Stream<AgentEvent> run(AgentInput input, {CancellationToken? cancel});
}
