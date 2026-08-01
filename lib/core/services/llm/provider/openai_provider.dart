/// OpenAI Cloud Provider（CLOUD-02）。
///
/// `defaultEndpoint='https://api.openai.com/v1'`，支持 Structured Output
/// （`response_format: json_schema`）。`testConnection` / `listModels` 复用
/// [openai_protocol.dart] 的 OpenAI-compatible HTTP 逻辑；`createRuntime`
/// 返回 [OpenAiRuntime]（[supportsPlanning]/[isPlanningImplemented] 均 true）。
///
/// 统一用 dio，不引 `http` 包、不引 AgentTracer（D1 安全红线）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// OpenAI Provider。
class OpenAiProvider implements CloudProvider {
  final Dio? _dio;

  const OpenAiProvider([this._dio]);

  @override
  String get id => 'openai';

  @override
  String get name => 'OpenAI';

  @override
  String get defaultEndpoint => 'https://api.openai.com/v1';

  @override
  Future<TestResult> testConnection(ProviderConfig config) {
    return openAiTestConnection(
      endpoint: config.endpoint.isEmpty
          ? defaultEndpoint
          : config.endpoint,
      apiKey: config.apiKey,
      modelName: config.modelName,
      dio: _dio,
    );
  }

  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) {
    return openAiListModels(
      endpoint: config.endpoint.isEmpty ? defaultEndpoint : config.endpoint,
      apiKey: config.apiKey,
      dio: _dio,
    );
  }

  @override
  LlmRuntime createRuntime(ProviderConfig config) {
    return OpenAiRuntime(
      config.endpoint.isEmpty ? config.copyWith(endpoint: defaultEndpoint) : config,
      dio: _dio,
    );
  }

  /// OpenAI 原生 Structured Outputs 保证干净 JSON。
  @override
  bool get supportsStructuredOutput => true;
}
