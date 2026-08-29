/// Anthropic tool_use 工具适配器（Phase 10，FC-04）。
///
/// 把 [NebulaService] 服务适配为 Anthropic tool_use 格式：
/// `{name, description, input_schema}`；
/// 解析 `content[].type=='tool_use'` 块（`name` + `input`）。
///
/// 扩展 AnthropicRuntime 占位（RESEARCH §LlmRuntime：现单 tool 'structured_output'
/// 占位，本 adapter 做多工具）。工具定义从 ServiceDescriptor 动态生成（不硬编码，
/// AC8）。工具输入消毒（WR-04）在 formatToolResult 前应用。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';

/// Anthropic tool_use 适配器。
class AnthropicToolAdapter extends LLMToolAdapter {
  const AnthropicToolAdapter();

  @override
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services) {
    return services.map((s) {
      return {
        // 工具名用原始 serviceId（CR-01b 双重前缀修复）
        'name': s.serviceId,
        'description': s.description,
        'input_schema': s.inputSchema.toJsonSchema(),
      };
    }).toList();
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
    return _parseToolCallsFromJson(buffer.toString());
  }

  @override
  Future<ReActStep> parseReActStep(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    // 聚合流为完整文本（每轮单独消息）。
    final buffer = StringBuffer();
    await for (final chunk in response) {
      buffer.write(chunk);
    }
    final text = buffer.toString().trim();
    if (text.isEmpty) return const ReActInvalid('空输出');
    // 优先原生 tool_use（Phase 10 原生 fc：AnthropicRuntime yield `{content:[...]}`，
    // 支持并行多 tool_use）。
    final native = _parseToolCallsFromJson(text);
    if (native.isNotEmpty) return ReActAction(native);
    // 非 JSON 的普通自然语言回答 → 收敛（ReActFinish），由调用方 yield 原文。
    // 与 OpenAiToolAdapter 对齐：有工具轮但模型既未输出 tool_use、也未输出 `{`
    // 开头的判别式 JSON（如端点降级/拒绝工具后直接回答自然语言）时，若漏此
    // 分支会被判 ReActInvalid 反复回填引导重试直至跑满 reactMaxTurns。
    if (!text.startsWith('{')) return const ReActFinish();
    // 回退判别式 JSON（`type:finish/action`），复用共享判别式解析。
    return LLMToolAdapter.parseReActStepDiscriminative(text, outputSchema);
  }

  /// 从 Anthropic content[].type=='tool_use' JSON 解析工具调用。
  static List<ToolCall> _parseToolCallsFromJson(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map && decoded['content'] is List) {
        final calls = <ToolCall>[];
        for (final block in decoded['content'] as List) {
          if (block is Map && block['type'] == 'tool_use' && block['name'] is String) {
            final input = block['input'];
            calls.add(
              ToolCall(
                name: block['name'] as String,
                arguments: input is Map
                    ? Map<String, dynamic>.from(input)
                    : <String, dynamic>{},
              ),
            );
          }
        }
        return calls;
      }
    } catch (_) {/* 非 tool_use JSON → 空 */}
    return const [];
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) {
    // 工具输入消毒（WR-04）：output 为字符串时去控制字符 + 截断
    final output = result.output is String
        ? _sanitizeText(result.output as String)
        : result.output;
    return ToolResultMessage(toolName: call.name, output: output);
  }

  static String _sanitizeText(String input) {
    final noControl = input.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
      '',
    );
    const maxLen = 4096;
    if (noControl.length <= maxLen) return noControl;
    return String.fromCharCodes(noControl.runes.take(maxLen).toList());
  }
}
