import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show ChatMessage;

/// 工具定义（不可变值对象）。
///
/// 对齐 llamadart `LlamaToolCallContent` / `LlamaToolResultContent` 的
/// name + arguments / output 序列化结构，为后续阶段接入真实 Tool 预留契约。
class ToolDefinition {
  /// 工具唯一名称（模型输出中用于匹配的 key）。
  final String name;

  /// 工具功能描述（注入 Prompt 供模型理解用途）。
  final String description;

  /// JSON-Schema 风格的参数描述（v1 仅占位，不强制校验）。
  final Map<String, dynamic> parameters;

  const ToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });
}

/// 一次工具调用请求（由模型输出的 tool_calls 解析得到）。
class ToolCall {
  /// 调用目标工具名（对应 [ToolDefinition.name]）。
  final String name;

  /// 调用参数（模型填充的 arguments）。
  final Map<String, dynamic> arguments;

  const ToolCall({required this.name, required this.arguments});
}

/// 工具执行结果（回传模型的内容）。
class ToolResult {
  /// 结果对应的工具名。
  final String name;

  /// 工具输出（字符串或结构化数据，v1 不约束具体类型）。
  final dynamic output;

  const ToolResult({required this.name, required this.output});
}

/// 工具结果消息（序列化回填 [ChatMessage] 的值对象，A5）。
///
/// 把一次工具执行结果封装为可回填对话的消息。经 [toChatMessage] 序列化为
/// `tool:<toolName> result=<output>` 文本，**工具结果消毒后回填**（防 prompt
/// injection 经工具输出污染 LLM context，T-10-04）。
class ToolResultMessage {
  /// 工具名。
  final String toolName;

  /// 工具输出（结构化或字符串）。
  final dynamic output;

  /// 原始 resultJson 字符串（可空）。
  final String? raw;

  const ToolResultMessage({required this.toolName, this.output, this.raw});

  /// 序列化为 [ChatMessage]（role='assistant'，content 为 `tool:<name> result=...`）。
  ChatMessage toChatMessage() {
    final out = output is String ? output : output?.toString() ?? '';
    return ChatMessage(
      role: 'assistant',
      content: 'tool:$toolName result=$out',
    );
  }
}
