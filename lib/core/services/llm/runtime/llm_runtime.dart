/// LLM 运行时抽象（RUNTIME-01）。
///
/// 本地/云端推理的上层统一接口：接收对话消息 + 可选 [outputSchema]（结构化
/// 输出契约），返回增量文本流。[LlamadartRuntime] 为本地实现，将
/// [outputSchema] 经 [SchemaToGrammar.toGBNF] 转 GBNF 注入底层通道。弱模型
/// 暂不具规划能力，[supportsPlanning] 恒 false。
///
/// 本文件为纯 Dart，**不 import package:flutter**（[ChatMessage] 为轻量值对象）。
library;

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 一次推理的单条对话消息（本地轻量类型，不依赖 llamadart 的
/// [LlamaChatMessage]，避免核心层耦合推理通道具体类型）。
///
/// [role] 取 'system' / 'user' / 'assistant'；[content] 为文本。由
/// [LlamadartRuntime] 在生成时映射为 [LlamaChatMessage]。
class ChatMessage {
  /// 角色：'system' / 'user' / 'assistant'。
  final String role;

  /// 消息文本。
  final String content;

  const ChatMessage({required this.role, required this.content});

  @override
  String toString() => 'ChatMessage($role: $content)';
}

/// LLM 运行时接口。
abstract class LlmRuntime {
  /// 流式生成：基于 [messages] 推理，返回增量文本块流。
  ///
  /// [outputSchema] 结构化输出契约（如 [SchemaObject]）；非空时实现应将其转
  /// 为受控解码约束（GBNF）注入底层通道，从源头保证输出可解析。[maxTokens] /
  /// [temp] / [penalty] 为采样参数。弱模型默认 [temp]=0.3（低温提升确定性）。
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  });

  /// 取消当前进行中的生成（停止底层订阅/关闭流）。
  void cancel();

  /// 是否支持 Agent 规划能力（弱模型恒 false，云端强模型可 override）。
  bool get supportsPlanning => false;

  /// 规划能力是否**已真实实现**。
  ///
  /// C1 收敛判据（Phase 2/6 硬化）：仅 [supportsPlanning] 为 true 不代表规划已可用——
  /// 占位态（如 [CloudRuntime]）会令 [generate] 抛 [UnsupportedError]。默认 `false`：
  /// 任何 runtime 设 [supportsPlanning]=true 却未 override 此 getter 时，从类型层杜绝
  /// C1 误路由（回落 [IntentMapStrategy] 而非启用规划路径），而非依赖每个子类都记得
  /// override。真实实现后 override 为 true 即可令 [AgentHub] 自动升级
  /// [AdaptiveRoutingStrategy]（AgentHub 零改动）。
  bool get isPlanningImplemented => false;

  /// 是否保证结构化输出（capability gate，Phase 8 CLOUD-08）。
  ///
  /// 结构化规划依赖 [outputSchema] 被**从源头受控约束**（本地 GBNF / OpenAI
  /// Structured Outputs / Anthropic tools）——模型不会吐出带标签的脏 JSON。
  /// 对忽略 `response_format` 的第三方/Custom 弱模型，无法保证结构化，故默认
  /// `true`（接口契约假设可约束），无法保证的 runtime（如 [CustomRuntime] 的
  /// 弱模型）override 为 `false`。
  ///
  /// [AgentHub._selectStrategy] 据此在 `supportsStructuredOutput == false` 时
  /// 回落 [IntentMapStrategy]，避免走 [LlmPlannerStrategy]（其用
  /// `outputSchema: planSchema`）时 `SchemaParser.parse` 对脏输出静默返回空计划。
  bool get supportsStructuredOutput => true;
}
