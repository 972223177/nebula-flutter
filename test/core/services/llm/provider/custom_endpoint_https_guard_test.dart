import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_endpoint_provider.dart';

/// AR-1 自定义端点非 HTTPS 阻止（Provider 行为层）：
/// CustomEndpointProvider.testConnection 对非 HTTPS 返回错误，listModels
/// 返回空，createRuntime 抛 ArgumentError——均在发起任何请求前拦截。
void main() {
  const insecureConfig = ProviderConfig(
    providerId: 'custom',
    apiKey: 'sk-test',
    endpoint: 'http://api.example.com/v1',
    modelName: 'qwen',
  );

  group('CustomEndpointProvider 非 HTTPS 端点（AR-1）', () {
    test('testConnection 对非 HTTPS 端点应返回 ok=false 且不发起请求', () async {
      final provider = const CustomEndpointProvider();
      final result = await provider.testConnection(insecureConfig);
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
      expect(result.error, contains('HTTPS'));
    });

    test('listModels 对非 HTTPS 端点应返回空列表', () async {
      final provider = const CustomEndpointProvider();
      final models = await provider.listModels(insecureConfig);
      expect(models, isEmpty);
    });

    test('createRuntime 对非 HTTPS 端点应抛 ArgumentError', () {
      final provider = const CustomEndpointProvider();
      expect(
        () => provider.createRuntime(insecureConfig),
        throwsArgumentError,
      );
    });
  });
}
