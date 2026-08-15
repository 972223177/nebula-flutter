/// Anthropic Cloud Provider（CLOUD-03）。
///
/// `defaultEndpoint='https://api.anthropic.com/v1'`，tool use 走 `tools` 字段。
/// `testConnection` 发最小 hello（`x-api-key` + `anthropic-version` header）。
/// 复制 OpenAI 模式，初版仅保证 [LlmRuntime] 契约可用。
/// 超时用共享的 [kTestConnectionTimeout]（10s，见 openai_protocol.dart）。
///
/// 统一用 dio，不引 `http` 包、不引 AgentTracer（D1 安全红线）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart'
    show kTestConnectionTimeout;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// Anthropic Provider。
class AnthropicProvider implements CloudProvider {
  final Dio? _dio;

  const AnthropicProvider([this._dio]);

  @override
  String get id => 'anthropic';

  @override
  String get name => 'Anthropic';

  @override
  String get defaultEndpoint => 'https://api.anthropic.com/v1';

  @override
  Future<TestResult> testConnection(ProviderConfig config) async {
    final stopwatch = Stopwatch()..start();
    final client = _dio ?? Dio();
    final endpoint = config.endpoint.isEmpty
        ? defaultEndpoint
        : config.endpoint;
    try {
      final request = client.post<Map<String, dynamic>>(
        '$endpoint/messages',
        data: {
          'model': config.modelName.isNotEmpty
              ? config.modelName
              : 'claude-3-5-sonnet-latest',
          'max_tokens': 1,
          'messages': [
            {'role': 'user', 'content': 'ping'},
          ],
        },
        options: Options(
          headers: {
            'x-api-key': config.apiKey,
            'anthropic-version': '2023-06-01',
            'Content-Type': 'application/json',
          },
          sendTimeout: kTestConnectionTimeout,
          connectTimeout: kTestConnectionTimeout,
          receiveTimeout: kTestConnectionTimeout,
        ),
      );
      await request.timeout(kTestConnectionTimeout);
      stopwatch.stop();
      return TestResult(ok: true, latency: stopwatch.elapsed);
    } on DioException catch (e) {
      stopwatch.stop();
      return TestResult(
        ok: false,
        latency: stopwatch.elapsed,
        error: e.message ?? 'connection failed',
      );
    } catch (e) {
      stopwatch.stop();
      return TestResult(ok: false, latency: stopwatch.elapsed, error: '$e');
    }
  }

  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) async {
    // Anthropic 无公开等价 listModels 接口；返回空列表并在注释说明平台限制，
    // 不阻塞 [LlmRuntime] 契约。
    return const [];
  }

  @override
  LlmRuntime createRuntime(ProviderConfig config) {
    return AnthropicRuntime(
      config.endpoint.isEmpty
          ? config.copyWith(endpoint: defaultEndpoint)
          : config,
      dio: _dio,
    );
  }

  /// Anthropic Messages tools 强制结构化输出，保证干净 JSON。
  @override
  bool get supportsStructuredOutput => true;
}
