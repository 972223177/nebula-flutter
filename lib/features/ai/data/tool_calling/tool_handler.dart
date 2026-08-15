import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';

/// 工具处理抽象接口。
///
/// 仿 [PlatformCapability] 抽象接口风格：具体 Tool 在后续阶段实现该接口，
/// v1 仅定义框架不注册任何 handler（[ToolPipeline] 构造传入 `const []`）。
abstract class ToolHandler {
  /// 该 handler 注册的工具定义列表，供 Prompt 注入预留。
  List<ToolDefinition> get definitions;

  /// 执行一次工具调用并返回结果。
  ///
  /// 错误传播铁律：异常直接抛出，由 [ToolPipeline.dispatch] 透传，不捕获。
  Future<ToolResult> handle(ToolCall call);
}
