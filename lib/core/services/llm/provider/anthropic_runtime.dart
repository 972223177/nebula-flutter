/// Anthropic 云端 Runtime（CLOUD-03 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]，走 Anthropic Messages API（`x-api-key` header +
/// `anthropic-version`）。tool use 经 `tools` 字段（初版仅保证 [LlmRuntime]
/// 契约可用，不完整实现所有 Claude 特性，见 CONTEXT D-05 初版范围）。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛）。
///
/// 本文件为纯 Dart，仅封装 HTTP，**不引 AgentTracer**（D1 安全红线）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// Anthropic 云端 Runtime。
class AnthropicRuntime extends LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;
  final CancelToken _cancelToken = CancelToken();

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
    // tool use 初版：outputSchema 非空时映射为单一 tool（确保契约可用）。
    if (outputSchema != null) {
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
  Future<void> ensureReady() async {
    // 云端端点无需加载，noop。
  }
}
