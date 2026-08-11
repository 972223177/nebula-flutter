import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

import 'dio_test_adapter.dart';

void main() {
  const config = ProviderConfig(
    providerId: 'anthropic',
    apiKey: 'sk-ant-test',
    endpoint: 'https://api.anthropic.com/v1',
    modelName: 'claude-3-5-sonnet',
  );

  group('AnthropicProvider', () {
    test('testConnection 成功分支应返回 ok=true', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'id': 'msg_123',
            'content': [
              {'type': 'text', 'text': 'pong'},
            ],
          },
        ),
      );
      final provider = AnthropicProvider(buildTestDio(adapter));
      final result = await provider.testConnection(config);
      expect(result.ok, isTrue);
      expect(result.error, isNull);
      expect(adapter.lastUri, contains('/messages'));
    });

    test('testConnection 失败分支应返回 ok=false', () async {
      final adapter = FakeDioAdapter(handler: (_) async => null);
      final provider = AnthropicProvider(buildTestDio(adapter));
      final result = await provider.testConnection(config);
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
    });

    test('listModels 应返回空列表（平台无公开接口）', () async {
      final provider = const AnthropicProvider();
      final models = await provider.listModels(config);
      expect(models, isEmpty);
    });

    test('createRuntime 应返回 isPlanningImplemented=true 的 AnthropicRuntime',
        () {
      final provider = const AnthropicProvider();
      final runtime = provider.createRuntime(config);
      expect(runtime, isA<AnthropicRuntime>());
      expect(runtime.supportsPlanning, isTrue);
      expect(runtime.isPlanningImplemented, isTrue);
    });
  });

  group('AnthropicRuntime', () {
    group('checkStatus（LLM-ENDPOINT-COMPAT §2.4）', () {
      test('apiKey 为空应返回 noApiKey', () async {
        const emptyKey = ProviderConfig(
          providerId: 'anthropic',
          apiKey: '',
          endpoint: 'https://api.anthropic.com/v1',
          modelName: 'claude-3-5-sonnet',
        );
        final runtime = AnthropicRuntime(emptyKey);
        final status = await runtime.checkStatus();
        expect(status.isAvailable, isFalse);
        expect(status.reason, equals(LlmUnavailableReason.noApiKey));
      });

      test('apiKey 已配置应返回 available', () async {
        final runtime = AnthropicRuntime(config);
        final status = await runtime.checkStatus();
        expect(status.isAvailable, isTrue);
      });
    });

    test('generate 应拼接 Messages API 请求并产出文本', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'content': [
              {'type': 'text', 'text': 'hello from claude'},
            ],
          },
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(
            messages: const [
              ChatMessage(role: 'user', content: 'hi'),
            ],
          )
          .toList();
      expect(chunks.join(''), contains('hello from claude'));
      expect(adapter.lastBody!['model'], 'claude-3-5-sonnet');
    });

    test('generate 请求体不应含 Anthropic 不支持的 penalty 参数（回归 CR）', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {'content': <dynamic>[]},
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'hi')],
            penalty: 1.5,
          )
          .toList();
      // Anthropic Messages API 不支持 presence_penalty/frequency_penalty，
      // 发送未知参数会返回 400。白名单断言防回归。
      final body = adapter.lastBody!;
      expect(body.containsKey('presence_penalty'), isFalse);
      expect(body.containsKey('frequency_penalty'), isFalse);
    });

    test('generate 带 outputSchema 应构造 tools 字段', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {'content': <dynamic>[]},
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
            outputSchema: const SchemaObject(properties: {}),
          )
          .toList();
      final tools = adapter.lastBody!['tools'] as List<dynamic>;
      expect(tools, isNotEmpty);
    });

    // Phase 10 原生 fc（10-A）：setTools 注入的工具优先于 outputSchema 单一 tool。
    test('setTools 后 generate 应写 _tools 进请求体（原生 fc）', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {'content': <dynamic>[]},
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {'name': 'web_search', 'input_schema': {'type': 'object'}},
        {'name': 'weather', 'input_schema': {'type': 'object'}},
      ]);
      await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
            outputSchema: const SchemaObject(properties: {}),
          )
          .toList();
      final tools = adapter.lastBody!['tools'] as List<dynamic>;
      expect(tools, hasLength(2), reason: 'setTools 注入 2 个工具应全部写入');
      // 不再回退到单一 structured_output 占位（避免双重 tool 冲突）。
      expect(
        tools.map((t) => (t as Map<String, dynamic>)['name']),
        isNot(contains('structured_output')),
      );
    });

    // Phase 10 原生 fc（10-A/B）：tool_use 块应被 yield 为完整 `{content:[...]}` JSON
    // （文本承载结构化，匹配 AnthropicToolAdapter 期望结构，支持并行多 tool_use）。
    test('generate 遇 tool_use 块应 yield {content:[...]} 完整 JSON', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'content': [
              {
                'type': 'tool_use',
                'id': 'toolu_01',
                'name': 'web_search',
                'input': {'query': 'AI'},
              },
            ],
          },
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
          )
          .toList();
      expect(chunks, isNotEmpty);
      final joined = chunks.join();
      // 10-B 改为一次 yield 完整 `{content:[tool_use...]}`（适配 adapter 反解析）。
      expect(joined, contains('"content"'));
      expect(joined, contains('tool_use'));
      expect(joined, contains('web_search'));
      expect(joined, contains('toolu_01'));
    });

    // Phase 10 原生 fc（10-B）：多个 tool_use 块应一次 yield 完整 content 数组。
    test('generate 遇多 tool_use 块应 yield content 数组（并行多工具）', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'content': [
              {
                'type': 'tool_use',
                'id': 'toolu_01',
                'name': 'web_search',
                'input': {'query': 'AI'},
              },
              {
                'type': 'tool_use',
                'id': 'toolu_02',
                'name': 'weather',
                'input': {'city': 'Beijing'},
              },
            ],
          },
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
          )
          .toList();
      expect(chunks.join(), contains('toolu_02'),
          reason: '两个 tool_use 应打包在同一 content 数组 yield');
      expect(chunks.join(), contains('weather'));
    });

    // Phase 10 原生 fc（10-B）：无 tool_use 时仍逐个 yield text 块。
    test('generate 仅 text 块应逐个 yield 文本', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'content': [
              {'type': 'text', 'text': 'hello '},
              {'type': 'text', 'text': 'world'},
            ],
          },
        ),
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(
            messages: const [ChatMessage(role: 'user', content: 'x')],
          )
          .toList();
      expect(chunks.join(), 'hello world');
    });
  });
}
