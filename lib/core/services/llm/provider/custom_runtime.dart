/// 自定义端点云端 Runtime（OpenAI-compatible，CLOUD-04 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]，复用 OpenAI 协议（`/chat/completions` + `tools` 兼容）。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛）。
/// **默认不注册**由 [CloudProviderRegistry] 保证（本类不参与 registerBuiltins）。
///
/// 本文件为纯 Dart，仅封装 HTTP，**不引 AgentTracer**（D1 安全红线）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_runtime.dart'
    show extractOpenAiText;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 自定义端点云端 Runtime（OpenAI-compatible）。
class CustomRuntime implements LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;
  final CancelToken _cancelToken = CancelToken();
  final bool _supportsStructuredOutput;

  CustomRuntime(
    this._config, {
    Dio? dio,
    bool supportsStructuredOutput = false,
  })  : _dio = dio ?? Dio(),
        // ignore: prefer_initializing_formals —— 私有字段无法用命名 `this._x` 初化。
        _supportsStructuredOutput = supportsStructuredOutput;

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    final endpoint = '${_config.endpoint}/chat/completions';
    final body = <String, dynamic>{
      'model': _config.modelName,
      'messages': messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
      'max_tokens': maxTokens,
      'temperature': temp,
      // WR-04：OpenAI-compatible 将 penalty 映射为 presence_penalty（0~2）。
      'presence_penalty': penalty.clamp(0.0, 2.0),
    };
    if (outputSchema != null) {
      body['response_format'] = {
        'type': 'json_schema',
        'json_schema': {
          'name': 'structured_output',
          'schema': outputSchema.toJsonSchema(),
        },
      };
    }

    final response = await _dio.post<Map<String, dynamic>>(
      endpoint,
      data: body,
      options: Options(
        headers: {
          'Authorization': 'Bearer ${_config.apiKey}',
          'Content-Type': 'application/json',
        },
      ),
      cancelToken: _cancelToken,
    );

    final text = extractOpenAiText(response.data);
    if (text != null && text.isNotEmpty) {
      yield text;
    }
  }

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel('CustomRuntime cancelled');
    }
  }

  @override
  bool get supportsPlanning => true;

  @override
  bool get isPlanningImplemented => true;

  /// CLOUD-08 capability gate：Custom 弱模型可能忽略 `response_format`，无法
  /// 保证结构化输出 → 不路由 schema 任务（回落 IntentMap，避免脏输出静默空计划）。
  /// 由 [CustomEndpointProvider] 的 `supportsStructuredOutput` 注入。
  @override
  bool get supportsStructuredOutput => _supportsStructuredOutput;
}
