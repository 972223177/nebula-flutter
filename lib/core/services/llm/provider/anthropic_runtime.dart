/// Anthropic 云端 Runtime（CLOUD-03 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]，走 Anthropic Messages API（`x-api-key` header +
/// `anthropic-version`）。tool use 经 `tools` 字段（初版仅保证 [LlmRuntime]
/// 契约可用，不完整实现所有 Claude 特性，见 CONTEXT D-05 初版范围）。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛）。
///
/// 本文件为纯 Dart，仅封装 HTTP，**不引 AgentTracer**（D1 安全红线）。
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// Anthropic 云端 Runtime。
class AnthropicRuntime extends LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;
  final CancelToken _cancelToken = CancelToken();

  /// 当前轮原生工具定义（Phase 10 原生 fc，经 [setTools] 注入）。
  /// 状态性：ReAct 循环串行调用，非重入安全。
  List<Map<String, dynamic>> _tools = const [];

  AnthropicRuntime(this._config, {Dio? dio}) : _dio = dio ?? Dio();

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    final endpoint = '${_config.endpoint}/messages';
    final body = <String, dynamic>{
      'model': _config.modelName,
      'max_tokens': maxTokens,
      'temperature': temp,
      // Anthropic Messages API **不支持** presence_penalty / frequency_penalty，
      // 发送未知参数会返回 400，故不写入请求体（CR：WR-04 修复曾误加导致
      // 整个 Anthropic 生成 400）。penalty 为 OpenAI 专属采样参数，Anthropic
      // 无等价映射，此处有意忽略（初版范围，见 CONTEXT D-05）。
      'messages': messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
    };
    // Phase 10 原生 fc：setTools 注入的 `_tools` 非空时优先写 `_tools`（真正的
    // 多工具），不再把 outputSchema 映射为单一 `structured_output`（避免双重 tool
    // 冲突）。outputSchema 契约仍由上层（ReAct 判别式）经 tool 的 input_schema 约束。
    if (_tools.isNotEmpty) {
      body['tools'] = _tools;
    } else if (outputSchema != null) {
      // tool use 初版：无 setTools 时 outputSchema 非空映射为单一 tool（契约可用）。
      body['tools'] = [
        {
          'name': 'structured_output',
          'input_schema': outputSchema.toJsonSchema(),
        },
      ];
    }

    final response = await _dio.post<Map<String, dynamic>>(
      endpoint,
      data: body,
      options: Options(
        headers: {
          'x-api-key': _config.apiKey,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
        },
      ),
      cancelToken: _cancelToken,
    );

    final data = response.data;
    if (data == null) return;
    final content = data['content'] as List<dynamic>? ?? const [];
    // Phase 10 原生 fc：先收集所有 tool_use 块，若有则**一次 yield 完整
    // `{content:[...]}` JSON**（匹配 AnthropicToolAdapter._parseToolCallsFromJson
    // 期望的 `decoded['content']` 结构，支持并行多 tool_use）；否则照常逐个
    // yield text 块。
    final toolUseBlocks = <Map<String, dynamic>>[
      for (final block in content)
        if (block is Map<String, dynamic> && block['type'] == 'tool_use')
          block,
    ];
    if (toolUseBlocks.isNotEmpty) {
      yield jsonEncode({'content': toolUseBlocks});
      return;
    }
    for (final block in content) {
      if (block is Map<String, dynamic> && block['type'] == 'text') {
        final text = block['text'];
        if (text is String && text.isNotEmpty) {
          yield text;
        }
      }
    }
  }

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel('AnthropicRuntime cancelled');
    }
  }

  @override
  void setTools(List<Map<String, dynamic>> tools) {
    _tools = List<Map<String, dynamic>>.unmodifiable(tools);
  }

  @override
  bool get supportsPlanning => true;

  @override
  bool get isPlanningImplemented => true;

  /// Anthropic Messages tools 强制结构化输出，保证干净 JSON。
  @override
  bool get supportsStructuredOutput => true;

  @override
  bool get isLocal => false;

  @override
  Future<LlmEndpointStatus> checkStatus() async {
    // 云端端点：Anthropic 为内置 Provider，endpoint 默认 https，不做 scheme 强校验
    // （与 AnthropicProvider 行为一致）；仅探测 apiKey 是否已配置。
    if (_config.apiKey.trim().isEmpty) {
      return const LlmEndpointStatus.unavailable(
        LlmUnavailableReason.noApiKey,
      );
    }
    return const LlmEndpointStatus.available();
  }

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 云端端点无需加载，noop（忽略 chatModel 入参，保证覆写签名兼容）。
  }
}
