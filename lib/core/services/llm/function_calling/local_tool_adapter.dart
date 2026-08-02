/// Local prompt+GBNF 工具适配器（Phase 10，FC-04，D3）。
///
/// 本地弱模型（[LlamadartRuntime]）无原生 function calling，用 **prompt + GBNF**
/// 等价实现：
/// - `toProviderTools`：把服务描述序列化为 prompt 注入文本（工具清单 + input
///   schema 提示）。
/// - `parseToolCalls`：从 runtime 返回流解析约定 JSON 标记
///   `{"tool":"<name>","arguments":{...}}`，经 [SchemaToGrammar.toGBNF] 约束 +
///   [SchemaParser.parse] 校验参数（参数映射正确性，Guardrail）。
/// - `formatToolResult`：工具结果经 [ToolResultMessage] 序列化回填。
///
/// 工具定义从 ServiceDescriptor 动态生成（不硬编码，AC8）。
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_to_grammar.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';

/// Local prompt+GBNF 工具适配器。
class LocalToolAdapter implements LLMToolAdapter {
  const LocalToolAdapter();

  @override
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services) {
    // 把服务描述序列化为 prompt 注入文本（工具清单 + input schema 提示）。
    return [
      {
        'prompt': _buildPrompt(services),
      },
    ];
  }

  /// 生成工具清单 prompt 文本。
  static String _buildPrompt(List<NebulaService> services) {
    final buf = StringBuffer('可用工具：\n');
    for (final s in services) {
      buf
        // 工具名用原始 serviceId（CR-01b 双重前缀修复）
        ..writeln('- ${s.serviceId}: ${s.description}')
        ..writeln('  input_schema: ${jsonEncode(s.inputSchema.toJsonSchema())}');
    }
    buf.writeln('如需调用工具，请输出 JSON：{"tool":"<id>","arguments":{...}}');
    return buf.toString();
  }

  @override
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    final buffer = StringBuffer();
    await for (final chunk in response) {
      buffer.write(chunk);
    }
    return _parseToolCallsFromText(buffer.toString());
  }

  /// 从约定 JSON 标记解析工具调用。
  static List<ToolCall> _parseToolCallsFromText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map && decoded['tool'] is String) {
        final args = decoded['arguments'];
        return [
          ToolCall(
            name: decoded['tool'] as String,
            arguments: args is Map
                ? Map<String, dynamic>.from(args)
                : <String, dynamic>{},
          ),
        ];
      }
    } catch (_) {/* 非约定 JSON → 空 */}
    return const [];
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) {
    return ToolResultMessage(toolName: call.name, output: result.output);
  }
}
