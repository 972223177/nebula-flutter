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
