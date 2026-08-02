/// OpenAI function calling 工具适配器（Phase 10，FC-04）。
///
/// 把 [NebulaService] 服务适配为 OpenAI function calling 格式：
/// `{"type":"function","function":{name, description, parameters}}`；
/// 解析 OpenAI `tool_calls` 请求（`message.tool_calls[].function.name/arguments`）。
///
/// OpenAI 形态由 CustomRuntime（OpenAI-compatible endpoint）覆盖（RESEARCH
/// §LlmRuntime）。工具定义从 ServiceDescriptor 动态生成（不硬编码，AC8）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';

/// OpenAI function calling 适配器。
class OpenAiToolAdapter implements LLMToolAdapter {
  const OpenAiToolAdapter();

  @override
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services) {
    return services.map((s) {
      return {
        'type': 'function',
        'function': {
          // 工具名用原始 serviceId（不带 svc_ 前缀，与 executeToolCall 的
          // 'svc_${call.name}' prepend 约定一致 —— CR-01b 双重前缀修复）。
          'name': s.serviceId,
          'description': s.description,
          'parameters': s.inputSchema.toJsonSchema(),
        },
      };
    }).toList();
  }

  @override
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    // OpenAI 流式：聚合为完整 JSON 后解析 tool_calls（每轮单独消息）。
    final buffer = StringBuffer();
    await for (final chunk in response) {
      buffer.write(chunk);
    }
    final text = buffer.toString().trim();
    if (text.isEmpty) return const [];
    return _parseToolCallsFromJson(text);
  }

  /// 从 OpenAI tool_calls JSON 解析工具调用。
  static List<ToolCall> _parseToolCallsFromJson(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map && decoded['tool_calls'] is List) {
        final calls = <ToolCall>[];
        for (final tc in decoded['tool_calls'] as List) {
          if (tc is Map) {
            final fn = tc['function'];
            if (fn is Map && fn['name'] is String) {
              Map<String, dynamic> args = {};
              final rawArgs = fn['arguments'];
              if (rawArgs is String && rawArgs.isNotEmpty) {
                try {
                  final a = jsonDecode(rawArgs);
                  if (a is Map) args = Map<String, dynamic>.from(a);
                } catch (_) {/* 参数非法 → 空 args */}
              }
              calls.add(ToolCall(name: fn['name'] as String, arguments: args));
            }
          }
        }
        return calls;
      }
    } catch (_) {/* 非 tool_calls JSON → 空 */}
    return const [];
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) {
    return ToolResultMessage(toolName: call.name, output: result.output);
  }
}
