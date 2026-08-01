/// 自定义端点 Cloud Provider（OpenAI-compatible，CLOUD-04）。
///
/// 接受任意 `endpoint`（vLLM / Together 等），复用 OpenAI 协议
/// （`/v1/models` + `/v1/chat/completions`）。**默认不注册**：进程启动的
/// [CloudProviderRegistry] 不包含本类，用户须经 `addCustom` 显式添加。
///
/// 统一用 dio，不引 `http` 包、不引 AgentTracer（D1 安全红线）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// 自定义端点 Provider（OpenAI-compatible）。
class CustomEndpointProvider implements CloudProvider {
  /// 用户指定的实例 id（经 [CloudProviderRegistry.addCustom] 的
  /// `config.providerId` 注入；默认 'custom'）。
  final String providerId;
  final Dio? _dio;

  /// 是否保证结构化输出（CLOUD-08 capability gate）。Custom 默认 `false`：
  /// 弱模型可能忽略 `response_format`，无法保证干净 JSON。接入方若确知端点
  /// 支持 Structured Outputs，可置 `true` 以路由结构化规划任务。
  @override
  final bool supportsStructuredOutput;

  const CustomEndpointProvider(
    [this._dio, this.providerId = 'custom', this.supportsStructuredOutput = false]);

  @override
  String get id => providerId;

  @override
  String get name => 'Custom';

  @override
  String get defaultEndpoint => '';

  @override
  Future<TestResult> testConnection(ProviderConfig config) {
    // AR-1：Custom 端点先校验 HTTPS，非法端点直接返回错误，不发起请求。
    final schemeErr = validateEndpointScheme(config.endpoint);
    if (schemeErr != null) {
      return Future.value(
        TestResult(ok: false, latency: Duration.zero, error: schemeErr),
      );
    }
    return openAiTestConnection(
      endpoint: config.endpoint,
      apiKey: config.apiKey,
      modelName: config.modelName,
      dio: _dio,
    );
  }

  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) {
    if (validateEndpointScheme(config.endpoint) != null) return Future.value(const []);
    return openAiListModels(
      endpoint: config.endpoint,
      apiKey: config.apiKey,
      dio: _dio,
    );
  }

  @override
  LlmRuntime createRuntime(ProviderConfig config) {
    final schemeErr = validateEndpointScheme(config.endpoint);
    if (schemeErr != null) {
      throw ArgumentError(schemeErr);
    }
    return CustomRuntime(
      config,
      dio: _dio,
      supportsStructuredOutput: supportsStructuredOutput,
    );
  }

}

