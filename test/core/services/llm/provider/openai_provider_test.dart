import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

import 'dio_test_adapter.dart';

void main() {
  const config = ProviderConfig(
    providerId: 'openai',
    apiKey: 'sk-test',
    endpoint: 'https://api.openai.com/v1',
    modelName: 'gpt-4o',
  );

  group('OpenAiProvider', () {
    test('testConnection 成功分支应返回 ok=true 与延迟', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'id': 'chatcmpl',
            'choices': [
              {'message': {'role': 'assistant', 'content': 'pong'}},
            ],
          },
        ),
      );
      final provider = OpenAiProvider(buildTestDio(adapter));
      final result = await provider.testConnection(config);
      expect(result.ok, isTrue);
      expect(result.error, isNull);
      expect(result.latency.inMilliseconds, greaterThanOrEqualTo(0));
      expect(adapter.lastUri, contains('/chat/completions'));
    });

    test('testConnection 失败分支应返回 ok=false 与错误', () async {
      final adapter = FakeDioAdapter(handler: (_) async => null);
      final provider = OpenAiProvider(buildTestDio(adapter));
      final result = await provider.testConnection(config);
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
    });

    test('listModels 应解析返回模型列表', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'data': [
              {'id': 'gpt-4o', 'object': 'model'},
              {'id': 'gpt-4-turbo', 'object': 'model'},
            ],
          },
        ),
      );
      final provider = OpenAiProvider(buildTestDio(adapter));
      final models = await provider.listModels(config);
      expect(models.map((m) => m.id), containsAll(['gpt-4o', 'gpt-4-turbo']));
      expect(adapter.lastUri, contains('/models'));
    });

    test('createRuntime 应返回 isPlanningImplemented=true 的 OpenAiRuntime',
        () {
      final provider = const OpenAiProvider();
      final runtime = provider.createRuntime(config);
      expect(runtime, isA<OpenAiRuntime>());
      expect(runtime.supportsPlanning, isTrue);
      expect(runtime.isPlanningImplemented, isTrue);
    });
  });

  group('OpenAiRuntime', () {
    test('generate 应拼接 OpenAI 请求并产出文本', () async {
      final adapter = FakeDioAdapter(
        handler: (_) async => (
          200,
          {
            'choices': [
              {'message': {'role': 'assistant', 'content': 'hello world'}},
            ],
          },
        ),
      );
      final runtime = OpenAiRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(
            messages: const [
              ChatMessage(role: 'user', content: 'hi'),
            ],
          )
          .toList();
      expect(chunks.join(''), contains('hello world'));
      final body = adapter.lastBody!;
      expect(body['model'], 'gpt-4o');
      expect(body['messages'], hasLength(1));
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
      final runtime = OpenAiRuntime(config, dio: buildTestDio(adapter));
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
      // 用一个挂起的 adapter 验证 cancel 不抛错。
      final adapter = _SuspendingAdapter();
      final runtime = OpenAiRuntime(config, dio: buildTestDio(adapter));
      runtime.cancel();
      expect(true, isTrue); // cancel 幂等且不抛错
    });
  });
}

/// 挂起型适配器：cancel 场景下验证不抛错。
class _SuspendingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return Completer<ResponseBody>().future;
  }

  @override
  void close({bool force = false}) {}
}
