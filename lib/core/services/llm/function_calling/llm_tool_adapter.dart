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
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';

/// ReAct 单轮解析结果（LangChain AgentAction/AgentFinish 对齐，Phase C）。
///
/// - [ReActFinish]：模型声明最终回答（收敛）。最终文本用流收集的原文
///   （assistant_service 的 `text` 变量），不在此携带。
/// - [ReActAction]：模型声明调用工具（携带解析出的 [ToolCall]）。
/// - [ReActInvalid]：输出无法解析/不合法（非约定 JSON / 缺 type），由调用方
///   回填引导重试，而非当作收敛产出（根治垃圾文本泄漏 UI，替代正则补丁）。
sealed class ReActStep {
  const ReActStep();
}

/// 收敛：模型给出最终回答。
class ReActFinish extends ReActStep {
  const ReActFinish([this.text]);
  /// 判别式 `{"type":"finish","text":"..."}` 提取的最终回答文本。
  /// 为 null 时由调用方用流收集的原文（默认实现/云端原生）。
  final String? text;
}

/// 工具调用：模型请求调用一个或多个工具。
class ReActAction extends ReActStep {
  const ReActAction(this.calls);
  final List<ToolCall> calls;
}

/// 非法输出：无法解析为约定 JSON / 判别分支不明确。
class ReActInvalid extends ReActStep {
  const ReActInvalid([this.reason = '']);
  final String reason;
}

/// 工具适配器抽象。
abstract class LLMToolAdapter {
  const LLMToolAdapter();

  /// 把服务列表转为本 provider 的工具定义格式。
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services);

  /// 解析模型返回流中的工具调用请求；无工具调用返回空列表。
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  });

  /// 解析单轮 ReAct 输出为判别式步骤（Phase C）。
  ///
  /// 默认实现回退到 [parseToolCalls]：空 → [ReActFinish]（收敛），非空 →
  /// [ReActAction]。云端原生 function calling 适配（OpenAI/Anthropic）沿用默认。
  /// 本地（[LocalToolAdapter]）覆写为判别式解析：用 `outputSchema`（判别式
  /// `type:finish/action` union）经 [SchemaParser] 判别 finish/action/invalid，
  /// 使收敛轮也有 GBNF 结构约束、垃圾输出归为 [ReActInvalid] 而非泄漏。
  Future<ReActStep> parseReActStep(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    final calls = await parseToolCalls(response, outputSchema: outputSchema);
    return calls.isEmpty ? const ReActFinish() : ReActAction(calls);
  }

  /// 把工具结果序列化为 [ToolResultMessage]（回填 ChatMessage）。
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result);

  /// 判别式单轮解析（Phase C，LangChain AgentFinish/AgentAction 对齐）。
  ///
  /// 用 [SchemaParser.parse] 按判别式 union schema（`type:finish/action`）校验
  /// 输出：
  /// - `type:action` 且 `tool`/`arguments` 通过 [outputSchema] 校验 → [ReActAction]
  ///   （含解析出的工具调用）；arguments 缺必填 → 校验失败 → [ReActInvalid]
  ///   （根治"空参调用"）。
  /// - `type:finish` → [ReActFinish]（收敛，携带判别式 `text` 字段）。
  /// - 非法 JSON / 缺 `type` / 校验失败 → [ReActInvalid]，由调用方回填引导重试
  ///   而非当作收敛产出（根治"垃圾文本泄漏 UI"）。
  ///
  /// 供 [LocalToolAdapter]（本地 prompt+GBNF）与云端 adapter
  /// （OpenAI/Anthropic 原生 fc 的判别式回退分支）复用。
  static ReActStep parseReActStepDiscriminative(
    String text,
    SchemaNode outputSchema,
  ) {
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
