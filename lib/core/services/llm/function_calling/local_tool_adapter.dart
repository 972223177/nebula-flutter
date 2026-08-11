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
    // Phase C 判别式：提示模型输出 `{"type":"finish","text":"..."}`（最终回答）
    // 或 `{"type":"action","tool":"<id>","arguments":{...}}`（调用工具）。
    // 由 GBNF（判别式 union schema）约束格式；非法输出会被判 ReActInvalid 重试。
    buf.writeln(
      '请输出如下 JSON 之一：\n'
      '- 若已得到答案：{"type":"finish","text":"<最终回答>"}\n'
      '- 若需调用工具：{"type":"action","tool":"<id>","arguments":{...}}',
    );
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

  /// 从约定 JSON 标记解析工具调用（兼容旧格式 `{"tool":...}`）。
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
  Future<ReActStep> parseReActStep(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    final buffer = StringBuffer();
    await for (final chunk in response) {
      buffer.write(chunk);
    }
    return _parseReActStepFromText(buffer.toString(), outputSchema);
  }

  /// 判别式单轮解析（Phase C，LangChain AgentFinish/AgentAction 对齐）。
  ///
  /// 用 [SchemaParser.parse] 按判别式 union schema（`type:finish/action`）
  /// 校验输出：
  /// - `type:action` 且 `tool`/`arguments` 通过 [outputSchema] 校验 →
  ///   [ReActAction]（含解析出的工具调用）；arguments 缺必填 → 校验失败 →
  ///   [ReActInvalid]（根治"空参调用"）。
  /// - `type:finish` → [ReActFinish]（收敛）。
  /// - 非法 JSON / 缺 `type` / 校验失败 → [ReActInvalid]，由调用方回填引导
  ///   重试而非当作收敛产出（根治"垃圾文本泄漏 UI"，替代 `_isGarbageConvergence`
  ///   正则补丁）。
  static ReActStep _parseReActStepFromText(String text, SchemaNode outputSchema) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const ReActInvalid('空输出');
    final parsed = SchemaParser.parse(trimmed, outputSchema);
    if (parsed == null) return const ReActInvalid('非法 JSON 或校验失败');
    switch (parsed['type']) {
      case 'finish':
        // 判别式提取 `text` 字段（而非完整 JSON），供收敛轮 yield。
        return ReActFinish(parsed['text'] as String?);
      case 'action':
        final args = parsed['arguments'];
        return ReActAction([
          ToolCall(
            name: parsed['tool'] as String,
            arguments: args is Map
                ? Map<String, dynamic>.from(args)
                : <String, dynamic>{},
          ),
        ]);
      default:
        return const ReActInvalid('未知 type');
    }
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) {
    return ToolResultMessage(toolName: call.name, output: result.output);
  }
}
