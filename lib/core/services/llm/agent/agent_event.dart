/// Agent 运行期事件流（sealed，Phase 7 可扩展子类）。
///
/// [Agent.run] 以 [Stream<AgentEvent>] 形式产出执行过程：思考 → 各 Skill 开始/结果
/// → 消息 → 完成/错误。sealed 保证调用方用 `switch(e)` 穷尽匹配，无需 default。
///
/// [AgentResult] 定义见同层 [agent.dart]，此处仅引用其类型。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent.dart';

/// Agent 事件（sealed：所有子类穷尽枚举）。
sealed class AgentEvent {
  const AgentEvent();
}

/// 思考事件：Agent 规划/决策时的中间思考文本（可观测、可调试）。
final class ThinkingEvent extends AgentEvent {
  /// 思考内容。
  final String thought;

  const ThinkingEvent(this.thought);
}

/// Skill 开始执行事件：携带待执行 Skill 名与入参。
final class SkillStartEvent extends AgentEvent {
  /// 待执行 Skill 名。
  final String skill;

  /// 传给 Skill 的入参。
  final Map<String, dynamic> input;

  const SkillStartEvent(this.skill, this.input);
}

/// Skill 执行完成事件：携带 Skill 名与结构化结果。
final class SkillResultEvent extends AgentEvent {
  /// 完成 Skill 名。
  final String skill;

  /// 结构化执行结果。
  final SkillResult result;

  const SkillResultEvent(this.skill, this.result);
}

/// 消息事件：Agent 产出的面向用户的自然语言消息。
final class MessageEvent extends AgentEvent {
  /// 消息文本。
  final String message;

  const MessageEvent(this.message);
}

/// 完成事件：携带聚合结果（成功/失败/空计划）。
final class DoneEvent extends AgentEvent {
  /// 聚合结果。
  final AgentResult result;

  const DoneEvent(this.result);
}

/// 错误事件：执行中捕获的异常（异常透传，不吞）。
final class ErrorEvent extends AgentEvent {
  /// 错误描述。
  final String error;

  /// 底层异常（可为 null）。
  final Object? cause;

  const ErrorEvent(this.error, [this.cause]);
}

/// 流式 token 事件：携带一段文本 chunk（经 Executor 从 [SkillTokenEvent] 转发）。
///
/// 当 Skill.isStreaming == true 时，Executor 遍历 [Skill.executeStream] 产出的
/// [SkillTokenEvent]，逐个转发为 [TokenEvent] 供下游（UI / 持久化）逐 token 渲染。
/// 非 token 事件（[SkillStartEvent] / [SkillResultEvent] / [DoneEvent]）不受影响。
final class TokenEvent extends AgentEvent {
  /// 本次产出的文本片段。
  final String chunk;

  const TokenEvent(this.chunk);
}
