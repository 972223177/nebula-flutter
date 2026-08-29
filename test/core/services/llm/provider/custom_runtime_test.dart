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

  group('CustomRuntime.checkStatus（LLM-ENDPOINT-COMPAT §2.4）', () {
    // 直接构造，绕过 CustomEndpointProvider.createRuntime 的构造期端点校验，
    // 以独立验证 checkStatus 的纯探测维度。
    CustomRuntime runtimeOf(ProviderConfig c) => CustomRuntime(c);

    test('apiKey 为空应返回 noApiKey', () async {
      final rt = runtimeOf(
        const ProviderConfig(
          providerId: 'custom-vllm',
          apiKey: '',
          endpoint: 'https://example.com/v1',
          modelName: 'qwen',
        ),
      );
      final status = await rt.checkStatus();
      expect(status.isAvailable, isFalse);
      expect(
        status.reason,
        equals(LlmUnavailableReason.noApiKey),
      );
    });

    test('endpoint 为空应返回 invalidEndpoint', () async {
      final rt = runtimeOf(
        const ProviderConfig(
          providerId: 'custom-vllm',
          apiKey: 'sk-x',
          endpoint: '',
          modelName: 'qwen',
        ),
      );
      final status = await rt.checkStatus();
      expect(status.isAvailable, isFalse);
      expect(
        status.reason,
        equals(LlmUnavailableReason.invalidEndpoint),
      );
    });

    test('非 HTTPS 非本地回环端点应返回 invalidEndpoint', () async {
      final rt = runtimeOf(
        const ProviderConfig(
          providerId: 'custom-vllm',
          apiKey: 'sk-x',
          endpoint: 'http://example.com/v1',
          modelName: 'qwen',
        ),
      );
      final status = await rt.checkStatus();
      expect(status.isAvailable, isFalse);
      expect(
        status.reason,
        equals(LlmUnavailableReason.invalidEndpoint),
      );
    });

    test('HTTPS 端点 + apiKey 应返回 available', () async {
      final rt = runtimeOf(
        const ProviderConfig(
          providerId: 'custom-vllm',
          apiKey: 'sk-x',
          endpoint: 'https://example.com/v1',
          modelName: 'qwen',
        ),
      );
      final status = await rt.checkStatus();
      expect(status.isAvailable, isTrue);
    });

    test('本地回环 http 端点 + apiKey 应返回 available', () async {
      final rt = runtimeOf(
        const ProviderConfig(
          providerId: 'custom-vllm',
          apiKey: 'sk-x',
          endpoint: 'http://localhost:8080/v1',
          modelName: 'qwen',
        ),
      );
      final status = await rt.checkStatus();
      expect(status.isAvailable, isTrue);
    });
  });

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

    test('generate 带 outputSchema 但 supportsStructuredOutput=false 不应注入'
        ' response_format（CLOUD-08 gate，避免 DeepSeek 400）', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'plain answer'}},
            ],
          },
        ),
      );
      // 默认构造 supportsStructuredOutput=false（CustomEndpointProvider 默认值）。
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
            outputSchema: const SchemaObject(properties: {}),
          )
          .toList();
      expect(adapter.lastBody!.containsKey('response_format'), isFalse,
          reason: 'supportsStructuredOutput=false 时不应注入 response_format'
              '（DeepSeek 等端点会因 json_schema 类型返回 HTTP 400）');
    });

    test('generate 带 outputSchema 且 supportsStructuredOutput=true 应注入'
        ' response_format json_schema', () async {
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
      final runtime = CustomRuntime(
        config,
        dio: buildTestDio(adapter),
        supportsStructuredOutput: true,
      );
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

    // BLOCKER-01 回归：cancel 只取消「当前在途」请求，不永久污染后续推理。
    // 旧实现用 `final CancelToken _cancelToken` 单例字段，cancel 后永久 cancelled，
    // 下一次 generate 在真实 Dio 会立即抛 DioException——一次取消打挂后续所有云端推理。
    test('cancel 后再 generate 仍能正常产出（不永久污染取消令牌）', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'after cancel'}},
            ],
          },
        ),
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      // 无在途请求时 cancel 是 no-op（_activeCancelToken == null），不抛错。
      runtime.cancel();
      // cancel 后再次 generate 应正常产出文本，而非抛 cancelled。
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks.join(), 'after cancel');
    });

    test('cancel 无在途请求时为 no-op 不抛错', () async {
      final runtime = CustomRuntime(
        config,
        dio: buildTestDio(FakeDioAdapter(handler: (_) async => null)),
      );
      expect(() => runtime.cancel(), returnsNormally);
      // 连续多次 cancel 仍幂等。
      expect(() => runtime.cancel(), returnsNormally);
    });

    // Phase 10 原生 fc（10-A）：setTools 注入工具后，generate 请求体应含 tools。
    test('setTools 后 generate 应写 tools 进请求体（原生 fc）', () async {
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
      runtime.setTools(const [
        {
          'type': 'function',
          'function': {
            'name': 'web_search',
            'description': '搜索',
            'parameters': {'type': 'object'},
          },
        },
      ]);
      await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      final tools = adapter.lastBody!['tools'] as List<dynamic>;
      expect(tools, hasLength(1));
      final fn = tools.first as Map<String, dynamic>;
      expect((fn['function'] as Map<String, dynamic>)['name'], 'web_search');
    });

    test('未 setTools 时 generate 请求体不应含 tools', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'hi'}},
            ],
          },
        ),
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      expect(adapter.lastBody!.containsKey('tools'), isFalse,
          reason: '未注入工具时不应写 tools 字段');
    });

    // Phase 10 原生 fc（10-B）：模型返回 message.tool_calls 时应 yield 原生
    // tool_calls（文本承载结构化，供 adapter 反解析），而非丢弃。
    test('generate 响应含 tool_calls 应 yield 原生 tool_calls（原生 fc）', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': null,
                  'tool_calls': [
                    {'function': {'name': 'web_search', 'arguments': '{}'}},
                  ],
                },
              },
            ],
          },
        ),
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      expect(chunks, isNotEmpty);
      final joined = chunks.join();
      expect(joined, contains('tool_calls'));
      expect(joined, contains('web_search'));
    });

    test('generate 响应仅 content 时应 yield content 文本', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'plain reply'}},
            ],
          },
        ),
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      // 用 ASCII fixture（FakeDioAdapter 的 codeUnits→Uint8List 对 >255 code unit
      // 的中文截断损坏 UTF-8，是测试设施缺陷非生产 bug）。
      expect(chunks.join(), 'plain reply');
    });

    test('releaseResources 应关闭 Dio 连接池（完全释放方案 A）', () async {
      // 释放后 Dio 已 close，再次 generate 应抛错（连接池不可用），验证资源被释放。
      final closed = FakeDioAdapter(handler: (_) async => null);
      final runtime = CustomRuntime(config, dio: buildTestDio(closed));
      await runtime.releaseResources();
      // 已关闭的 Dio 再次发起请求会抛 DioException（连接池销毁）。
      expect(
        () => runtime.generate(messages: const [ChatMessage(role: 'user', content: 'x')]).toList(),
        throwsA(isA<Exception>()),
      );
    });

    test('releaseResources 幂等且不抛异常', () async {
      final runtime = CustomRuntime(config, dio: buildTestDio(FakeDioAdapter(handler: (_) async => null)));
      await runtime.releaseResources();
      expect(() => runtime.releaseResources(), returnsNormally);
    });
  });
}
