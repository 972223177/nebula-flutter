import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_handler.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_pipeline.dart';

class _FakeHandler extends ToolHandler {
  @override
  List<ToolDefinition> get definitions => const [
        ToolDefinition(name: 'echo', description: 'echo back', parameters: {}),
      ];

  @override
  Future<ToolResult> handle(ToolCall call) async =>
      ToolResult(name: call.name, output: call.arguments);
}

void main() {
  group('ToolDefinition', () {
    test('是不可变值对象，含 name/description/parameters', () {
      const d = ToolDefinition(
        name: 'x',
        description: 'd',
        parameters: {'k': 'v'},
      );
      expect(d.name, 'x');
      expect(d.description, 'd');
      expect(d.parameters, {'k': 'v'});
    });

    test('ToolCall / ToolResult 可构造', () {
      const call = ToolCall(name: 'x', arguments: {'a': 1});
      const result = ToolResult(name: 'x', output: 'ok');
      expect(call.name, 'x');
      expect(result.output, 'ok');
    });
  });

  group('ToolPipeline', () {
    test('无 handler 时 dispatch 返回 null', () async {
      final pipeline = ToolPipeline(const []);
      expect(
        await pipeline.dispatch(const ToolCall(name: 'x', arguments: {})),
        isNull,
      );
    });

    test('匹配 handler 的 name 时 dispatch 返回结果', () async {
      final pipeline = ToolPipeline([_FakeHandler()]);
      final r = await pipeline
          .dispatch(const ToolCall(name: 'echo', arguments: {'a': 1}));
      expect(r, isNotNull);
      expect(r!.name, 'echo');
    });

    test('definitions 汇总所有 handler 暴露的定义', () {
      final pipeline = ToolPipeline([_FakeHandler()]);
      expect(pipeline.definitions().length, 1);
      expect(pipeline.definitions().first.name, 'echo');
    });
  });
}
