/// 工具执行结果（纯值对象，schema 层公共基础）。
///
/// 本类为**零依赖**值对象，下沉至 schema 层（结构化输出公共基础），供
/// [GroundingChecker]（schema 层，忠实度校验）与 function_calling 层（工具
/// 适配/执行编排）共享，**消除 schema ↔ function_calling 模块环**（原
/// grounding_checker import function_calling/tool_definition.dart 成环）。
///
/// function_calling 层经 `tool_definition.dart` re-export 保持向后兼容。
library;

/// 工具执行结果。
class ToolResult {
  /// 结果对应的工具名。
  final String name;

  /// 工具输出（字符串或结构化数据，v1 不约束具体类型）。
  final dynamic output;

  const ToolResult({required this.name, required this.output});
}
