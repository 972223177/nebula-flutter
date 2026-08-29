import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart'
    show ProviderConfig;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

import 'dio_test_adapter.dart';

void main() {
  const config = ProviderConfig(
    providerId: 'anthropic',
    apiKey: 'sk-ant-test',
    endpoint: 'https://api.anthropic.com/v1',
    modelName: 'claude-3-5-sonnet',
  );

  group('AnthropicRuntime SSE 流式', () {
    test('纯文本轮：text_delta 逐块即时 yield（真流式/打字机前置）', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"你"}}',
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"好"}}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks, ['你', '好']);
      expect(adapter.lastBody!['stream'], isTrue);
    });

    test('纯文本轮经跨 chunk 切分也应完整拼接', () async {
      final adapter = SseDioAdapter(
        [
          '{"type":"content_block_delta","delta":{"type":"text_delta","text":"hello "}}',
          '{"type":"content_block_delta","delta":{"type":"text_delta","text":"world"}}',
          '{"type":"message_stop"}',
        ],
        chunkSizes: [10, 10, 10],
      );
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks.join(), 'hello world');
    });

    test('tool_use 增量聚合：partial_json 拼接后一次性 yield content JSON', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"toolu_1","name":"web_search"}}',
        '{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\\"query\\": \\"neb"}}',
        '{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"ula\\"}"}}',
        '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"废弃文本"}}', // tool_use 后 text 应丢弃
        '{"type":"content_block_stop","index":0}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {
          'name': 'web_search',
          'description': '搜索',
          'input_schema': {'type': 'object'},
        },
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      expect(chunks, hasLength(1));
      final decoded = jsonDecode(chunks.single) as Map<String, dynamic>;
      final content = decoded['content'] as List<dynamic>;
      expect(content, hasLength(1));
      final tool = content.first as Map<String, dynamic>;
      expect(tool['type'], 'tool_use');
      expect(tool['id'], 'toolu_1');
      expect(tool['name'], 'web_search');
      expect(tool['input'], {'query': 'nebula'},
          reason: 'partial_json 增量应拼接并解析为完整对象');
    });

    test('并行多 tool_use 块应按块聚合', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"a","name":"tool_a"}}',
        '{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{}"}}',
        '{"type":"content_block_stop","index":0}',
        '{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"b","name":"tool_b"}}',
        '{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{}"}}',
        '{"type":"content_block_stop","index":1}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {'name': 'tool_a'},
        {'name': 'tool_b'},
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      final decoded = jsonDecode(chunks.single) as Map<String, dynamic>;
      final content = decoded['content'] as List<dynamic>;
      expect(content, hasLength(2));
      expect((content[0] as Map<String, dynamic>)['id'], 'a');
      expect((content[1] as Map<String, dynamic>)['id'], 'b');
    });

    test('带 tools 轮但模型纯文本响应：应整包一次 yield 文本', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"tool未触发"}}',
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"，直接文本"}}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {'name': 'web_search'},
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      expect(chunks, hasLength(1));
      expect(chunks.single, 'tool未触发，直接文本');
    });

    test('单事件 JSON 损坏应跳过不中断整流', () async {
      final adapter = SseDioAdapter([
        '{"type": 损坏事件}',
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"ok"}}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks, ['ok']);
    });

    test('partial_json 损坏（非 JSON）应兜底空对象', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"t","name":"tool"}}',
        '{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{broken"}}',
        '{"type":"content_block_stop","index":0}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {'name': 'tool'},
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      final decoded = jsonDecode(chunks.single) as Map<String, dynamic>;
      final tool = (decoded['content'] as List<dynamic>).first
          as Map<String, dynamic>;
      expect(tool['input'], const {},
          reason: '损坏 partial_json 兜底为空对象，不抛错');
    });

    // BLOCKER-01 回归：cancel 只取消「当前在途」请求，不永久污染后续推理。
    test('cancel 后再 generate 仍能正常产出（不永久污染取消令牌）', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"after cancel"}}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      // 无在途请求时 cancel 是 no-op，不抛错。
      runtime.cancel();
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks, ['after cancel']);
    });

    test('releaseResources 应关闭 Dio 连接池（云→云切换释放）', () async {
      final adapter = SseDioAdapter([
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"x"}}',
        '{"type":"message_stop"}',
      ]);
      final runtime = AnthropicRuntime(config, dio: buildTestDio(adapter));
      await runtime.releaseResources();
      // 已关闭的 Dio 再次发起请求会抛异常（连接池销毁）。
      expect(
        () => runtime
            .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
            .toList(),
        throwsA(isA<Exception>()),
      );
    });
  });
}
