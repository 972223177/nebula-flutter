import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/openai_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// OpenAI 工具适配器 parseReActStep 行为测试（Phase 10 + 2026-08-15 修复）。
///
/// 覆盖核心收敛语义：无 response_format 约束的云端端点（如 DeepSeek，
/// supportsStructuredOutput=false）直接输出普通自然语言回答时，应判为
/// [ReActFinish]（收敛）而非 [ReActInvalid]，避免反复回填引导重试直至
/// 跑满 reactMaxTurns 导致普通回答永不收敛。
void main() {
  const adapter = OpenAiToolAdapter();
  const emptySchema = SchemaObject(properties: {});

  /// 把单段文本包装为响应流。
  Stream<String> stream(String text) => Stream.fromIterable([text]);

  group('OpenAiToolAdapter.parseReActStep', () {
    test('原生 tool_calls JSON 应返回 ReActAction', () async {
      const text = '{"tool_calls":[{"function":{"name":"web_search",'
          '"arguments":"{\\"query\\":\\"nebula\\"}"}}]}';
      final step = await adapter.parseReActStep(
        stream(text),
        outputSchema: emptySchema,
      );
      expect(step, isA<ReActAction>());
      final action = step as ReActAction;
      expect(action.calls.single.name, 'web_search');
    });

    test('普通自然语言回答（非 JSON）应返回 ReActFinish 而非 ReActInvalid', () async {
      const text = 'Nebula 是一个开源的 AI 编码助手，支持在编辑器中使用。';
      final step = await adapter.parseReActStep(
        stream(text),
        outputSchema: emptySchema,
      );
      expect(step, isA<ReActFinish>(),
          reason: '无 response_format 约束的云端端点直接回答应视为收敛');
    });

    test('判别式 finish JSON 应返回 ReActFinish', () async {
      const text = '{"type":"finish","text":"这是最终回答"}';
      final step = await adapter.parseReActStep(
        stream(text),
        outputSchema: emptySchema,
      );
      expect(step, isA<ReActFinish>());
    });

    test('判别式 action JSON 应返回 ReActAction', () async {
      const text =
          '{"type":"action","tool":"web_search","arguments":{"query":"x"}}';
      final step = await adapter.parseReActStep(
        stream(text),
        outputSchema: emptySchema,
      );
      expect(step, isA<ReActAction>());
    });

    test('空输出应返回 ReActInvalid', () async {
      final step = await adapter.parseReActStep(
        stream('   '),
        outputSchema: emptySchema,
      );
      expect(step, isA<ReActInvalid>());
    });

    test('以 { 开头的非法 JSON 仍应返回 ReActInvalid（触发回填重试）', () async {
      const text = '{"type":"unknown","foo":';
      final step = await adapter.parseReActStep(
        stream(text),
        outputSchema: emptySchema,
      );
      expect(step, isA<ReActInvalid>(),
          reason: '以 { 开头的残缺 JSON 应走判别式解析判为 invalid，而非收敛');
    });
  });
}
