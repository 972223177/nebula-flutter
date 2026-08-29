import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart'
    show ProviderConfig;
import 'package:nebula_flutter/core/services/llm/provider/custom_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

import 'dio_test_adapter.dart';

void main() {
  const config = ProviderConfig(
    providerId: 'custom-vllm',
    apiKey: 'sk-local',
    endpoint: 'http://localhost:8080/v1',
    modelName: 'qwen',
  );

  group('CustomRuntime SSE 流式', () {
    test('纯文本轮：无 tools/schema 时逐块即时 yield（真流式/打字机前置）', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{"content":"你"}}]}',
        '{"choices":[{"delta":{"content":"好"}}]}',
        '{"choices":[{"delta":{"content":""}}]}',
        '{"choices":[{"delta":{}}]}',
        '{"choices":[{"delta":{"content":"!"},"finish_reason":"stop"}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks, ['你', '好', '!'],
          reason: '纯文本轮应逐块 yield 而非整包一次吐');
      expect(adapter.lastBody!['stream'], isTrue,
          reason: '请求体必须带 stream:true');
    });

    test('纯文本轮经跨 chunk 切分也应完整拼接', () async {
      final adapter = SseDioAdapter(
        [
          '{"choices":[{"delta":{"content":"hello "}}]}',
          '{"choices":[{"delta":{"content":"world"}}]}',
          '[DONE]',
        ],
        chunkSizes: [7, 7, 7],
      );
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks.join(), 'hello world');
    });

    test('带 tools 轮：tool_calls 增量聚合后一次性 yield 完整 JSON', () async {
      final adapter = SseDioAdapter([
        // tool_calls 按 index 分片到来（arguments 是增量 JSON 片段）
        '{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"web_search","arguments":"{\\"query"}}]}}]}',
        '{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\":\\"nebula\\"}"}}]}}]}',
        '{"choices":[{"delta":{"content":"废弃文本"}}]}', // tool 后 text 应丢弃
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {
          'type': 'function',
          'function': {'name': 'web_search', 'parameters': {'type': 'object'}},
        },
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      expect(chunks, hasLength(1));
      final decoded = jsonDecode(chunks.single) as Map<String, dynamic>;
      final tools = decoded['tool_calls'] as List<dynamic>;
      expect(tools, hasLength(1));
      final fn = (tools.first as Map<String, dynamic>)['function']
          as Map<String, dynamic>;
      expect(fn['name'], 'web_search');
      expect(fn['arguments'], '{"query":"nebula"}',
          reason: '增量 arguments 片段应跨事件拼接为完整 JSON');
      expect(decoded.containsKey('content'), isFalse,
          reason: '出现 tool_calls 后 text 应丢弃（整包语义）');
    });

    test('并行多 tool_calls 应按 index 序聚合', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{"tool_calls":[{"index":1,"id":"b","function":{"name":"tool_b","arguments":"{}"}}]}}]}',
        '{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"tool_a","arguments":"{}"}}]}}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {'type': 'function', 'function': {'name': 'tool_a'}},
        {'type': 'function', 'function': {'name': 'tool_b'}},
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      final decoded = jsonDecode(chunks.single) as Map<String, dynamic>;
      final tools = decoded['tool_calls'] as List<dynamic>;
      expect(tools, hasLength(2));
      expect(
        (tools[0] as Map<String, dynamic>)['id'],
        'a',
        reason: '应按 index 升序排列（先 index 0 后 index 1）',
      );
      expect((tools[1] as Map<String, dynamic>)['id'], 'b');
    });

    test('带 tools 轮但模型纯文本响应：应整包一次 yield 文本', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{"content":"tool未触发"}}]}',
        '{"choices":[{"delta":{"content":"，直接文本"}}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      runtime.setTools(const [
        {'type': 'function', 'function': {'name': 'web_search'}},
      ]);
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'x')])
          .toList();
      expect(chunks, hasLength(1));
      expect(chunks.single, 'tool未触发，直接文本',
          reason: '有 tools 时纯文本应缓冲为单块整包（保持整包语义）');
    });

    test('单事件 JSON 损坏应跳过不中断整流', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{...损坏}}]}', // 损坏事件
        '{"choices":[{"delta":{"content":"ok"}}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks, ['ok']);
    });

    test('流中无任何 delta 应产出空流', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{}}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: 'hi')])
          .toList();
      expect(chunks, isEmpty);
    });

    // BLOCKER 回归（2026-08-29）：DeepSeek 推理模型（R1 系）把思考链输出在
    // `reasoning_content`，`content` 全程 null——此前只读 content 整轮丢弃，
    // UI 空气泡。修复后：content 非空进气泡；reasoning 默认不进气泡（不展示），
    // 仅经 [onReasoningChunk] 出口暴露（后续拓展点）。
    test('DeepSeek 推理模型：content 非空进气泡，reasoning 默认不进气泡', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{"role":"assistant","content":null,"reasoning_content":"我们"}}]}',
        '{"choices":[{"delta":{"content":null,"reasoning_content":"需要"}}]}',
        '{"choices":[{"delta":{"content":"正式回答"}}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: '讲冷笑话')])
          .toList();
      expect(chunks.join(), '正式回答',
          reason: 'content 非空才进气泡；reasoning_content 默认丢弃不进气泡');
    });

    test('DeepSeek 推理模型：注入 onReasoningChunk 后 reasoning 走出口', () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{"role":"assistant","content":null,"reasoning_content":"思考中"}}]}',
        '{"choices":[{"delta":{"content":null,"reasoning_content":"继续思考"}}]}',
        '{"choices":[{"delta":{"content":"最终回答"}}]}',
        '[DONE]',
      ]);
      final reasoningBuf = StringBuffer();
      final runtime = CustomRuntime(
        config,
        dio: buildTestDio(adapter),
        onReasoningChunk: reasoningBuf.write,
      );
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: '讲冷笑话')])
          .toList();
      expect(chunks.join(), '最终回答',
          reason: 'content 仍进气泡，reasoning 不进气泡');
      expect(reasoningBuf.toString(), '思考中继续思考',
          reason: 'reasoning_content 应经 onReasoningChunk 出口逐 chunk 暴露');
    });

    test('DeepSeek 推理模型：整轮仅 reasoning 时气泡为空（思考链不展示，降级可接受）',
        () async {
      final adapter = SseDioAdapter([
        '{"choices":[{"delta":{"role":"assistant","content":null,"reasoning_content":"思考中"}}]}',
        '{"choices":[{"delta":{"content":null,"reasoning_content":"继续思考"}}]}',
        '[DONE]',
      ]);
      final runtime = CustomRuntime(config, dio: buildTestDio(adapter));
      final chunks = await runtime
          .generate(messages: const [ChatMessage(role: 'user', content: '讲冷笑话')])
          .toList();
      expect(chunks, isEmpty,
          reason: '未注入出口时整轮仅 reasoning 的气泡为空（思考链不展示，'
              '由 maxTokens 放大保证正常模型必有正文）');
    });
  });
}
