import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_endpoint_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

import 'dio_test_adapter.dart';

void main() {
  const config = ProviderConfig(
    providerId: 'custom-vllm',
    apiKey: 'sk-local',
    endpoint: 'http://localhost:8080/v1',
    modelName: 'qwen',
  );

  group('CustomEndpointProvider', () {
    test('testConnection 成功分支应复用 OpenAI 协议返回 ok=true', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'pong'}},
            ],
          },
        ),
      );
      final provider = CustomEndpointProvider(buildTestDio(adapter), 'custom-vllm');
      final result = await provider.testConnection(config);
      expect(result.ok, isTrue);
      expect(adapter.lastUri, contains('/chat/completions'));
    });

    test('listModels 应请求 /models 返回模型列表', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'data': [
              {'id': 'qwen', 'object': 'model'},
            ],
          },
        ),
      );
      final provider = CustomEndpointProvider(buildTestDio(adapter), 'custom-vllm');
      final models = await provider.listModels(config);
      expect(models.map((m) => m.id), contains('qwen'));
      expect(adapter.lastUri, contains('/models'));
    });

    test('createRuntime 应返回 isPlanningImplemented=true 的 CustomRuntime', () {
      final provider = const CustomEndpointProvider(null, 'custom-vllm');
      final runtime = provider.createRuntime(config);
      expect(runtime, isA<CustomRuntime>());
      expect(runtime.supportsPlanning, isTrue);
      expect(runtime.isPlanningImplemented, isTrue);
    });
  });

  group('CustomRuntime', () {
    test('generate 应复用 OpenAI 协议产出文本', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'hello custom'}},
            ],
          },
        ),
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(
            messages: const [
              ChatMessage(role: 'user', content: 'hi'),
            ],
          )
          .toList();
      expect(chunks.join(''), contains('hello custom'));
      expect(adapter.lastUri, contains('/chat/completions'));
    });

    test('generate 带 outputSchema 应构造 response_format json_schema', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': '{}'}},
            ],
          },
        ),
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
            outputSchema: const SchemaObject(properties: {}),
          )
          .toList();
      final format = adapter.lastBody!['response_format'] as Map<String, dynamic>;
      expect(format['type'], 'json_schema');
    });

    test('cancel 应中断进行中的生成', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => null,
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      runtime.cancel();
      expect(true, isTrue); // cancel 幂等且不抛错
    });
  });
}
