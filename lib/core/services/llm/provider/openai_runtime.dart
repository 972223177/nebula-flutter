/// OpenAI 云端 Runtime（CLOUD-02 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]：`outputSchema` 非空时走 `response_format: {type:
/// 'json_schema', ...}` 结构化输出；`cancel()` 经 [CancelToken] 透传中断流。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛：真实规划
/// 能力已实现，AgentHub 可正确升级 [AdaptiveRoutingStrategy]）。
///
/// 本文件为纯 Dart，仅封装 HTTP（不 import package:flutter），**不引
/// AgentTracer**（D1 安全红线：避免泄露 API Key）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// OpenAI 云端 Runtime。
class OpenAiRuntime implements LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;
  final CancelToken _cancelToken = CancelToken();

  OpenAiRuntime(this._config, {Dio? dio}) : _dio = dio ?? Dio();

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
      // penalty 在 OpenAI 无直映射，映射为 presence_penalty 的近似（0~2）。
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

    final data = response.data;
    if (data == null) return;
    final choices = data['choices'] as List<dynamic>? ?? const [];
    for (final choice in choices) {
      final text = (choice as Map<String, dynamic>)['message']?['content'];
      if (text is String && text.isNotEmpty) {
        yield text;
      }
    }
  }

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel('OpenAiRuntime cancelled');
    }
  }

  /// 意图声明 + 能力事实：云端强模型真实支持规划（C1 收敛）。
  @override
  bool get supportsPlanning => true;

  @override
  bool get isPlanningImplemented => true;

  /// OpenAI Structured Outputs 保证干净 JSON，可路由结构化任务。
  @override
  bool get supportsStructuredOutput => true;
}

/// 解析 OpenAI chat completion 响应文本（供 custom runtime 复用）。
String? extractOpenAiText(Object? data) {
  if (data is! Map<String, dynamic>) return null;
  final choices = data['choices'] as List<dynamic>? ?? const [];
  for (final choice in choices) {
    if (choice is Map<String, dynamic>) {
      final text = choice['message']?['content'];
      if (text is String) return text;
    }
  }
  return null;
}
