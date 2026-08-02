/// LLMToolAdapter：provider 无关的工具定义/解析抽象（Phase 10，FC-04）。
///
/// 把 [NebulaService] 的 service schema 适配为各 LLM provider 的 function-calling
/// / tool-use 格式（R2 旁路：不改 [LlmRuntime.generate] 签名），解析模型返回的
/// tool_use 请求，并把工具结果经 [ToolResultMessage] 序列化回填。
///
/// **不硬编码工具定义**（AC8）：工具列表从 [NebulaService] 动态生成——后端新增
/// 服务客户端零发版。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/function_calling/anthropic_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/openai_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';

/// 工具适配器抽象。
abstract class LLMToolAdapter {
  /// 把服务列表转为本 provider 的工具定义格式。
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services);

  /// 解析模型返回流中的工具调用请求；无工具调用返回空列表。
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  });

  /// 把工具结果序列化为 [ToolResultMessage]（回填 ChatMessage）。
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result);

  /// 按 [runtime] 类型/能力分派到对应实现。
  ///
  /// - [AnthropicRuntime] → Anthropic tool_use 适配
  /// - 非 local 的云端 runtime（CustomRuntime / OpenAI-compatible）→ OpenAI fc 适配
  /// - local（LlamadartRuntime）→ Local prompt+GBNF 等价实现（D3）
  /// - 未知类型 → 回落 [LocalToolAdapter]（保守，走 prompt+GBNF）
  static LLMToolAdapter forProvider(LlmRuntime runtime) {
    final rt = runtime;
    // 云端 Anthropic
    if (rt is AnthropicRuntime) return const AnthropicToolAdapter();
    // 本地（弱模型，D3：prompt+GBNF，不预留原生 fc）
    if (rt.isLocal) return const LocalToolAdapter();
    // 其余云端（CustomRuntime / OpenAI-compatible）→ OpenAI function calling
    return const OpenAiToolAdapter();
  }
}
