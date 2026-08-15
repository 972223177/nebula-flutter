import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_handler.dart';

/// per-request 工具传递管道（v1 仅管道，不实现具体 Tool）。
///
/// 持有已注册的 [ToolHandler] 列表；[dispatch] 按工具名匹配对应 handler
/// 并分发执行，[definitions] 汇总所有 handler 暴露的工具定义（供 Prompt 注入）。
class ToolPipeline {
  final List<ToolHandler> _handlers;

  /// 构造注入 handler 列表（v1 传入 `const []`，不注册具体 Tool）。
  ToolPipeline(this._handlers);

  /// 按 [ToolCall.name] 匹配 handler 并分发执行。
  ///
  /// 无匹配 handler 时返回 `null`；匹配命中时调用 [ToolHandler.handle]，
  /// 异常直接透传（铁律：不捕获）。
  Future<ToolResult?> dispatch(ToolCall call) async {
    for (final handler in _handlers) {
      if (handler.definitions.any((d) => d.name == call.name)) {
        return handler.handle(call);
      }
    }
    return null;
  }

  /// 汇总所有 handler 暴露的工具定义（供 Prompt 注入预留）。
  List<ToolDefinition> definitions() =>
      _handlers.expand((h) => h.definitions).toList();
}
