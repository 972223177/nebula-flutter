// LLMToolAdapter 单测（Phase 10，FC-04）。
//
// 覆盖：toProviderTools 动态生成、parseToolCalls（OpenAI/Anthropic/Local）、
// formatToolResult、forProvider 分派、Local GBNF+SchemaParser。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart' show SkillRiskLevel;
import 'package:nebula_flutter/core/services/llm/function_calling/anthropic_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/openai_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';

NebulaService _svc({
  required String serviceId,
  String name = '网页搜索',
  String description = '搜索互联网信息',
}) => NebulaService(
  repo: _FakeRepo(),
  serviceId: serviceId,
  name: name,
  version: '1.0.0',
  description: description,
  category: 'search',
  requiresUserConsent: false,
  riskLevel: SkillRiskLevel.low,
  inputSchema: const SchemaObject(
    properties: {
      'query': SchemaField(SchemaString(), required: true),
    },
    required: ['query'],
  ),
  outputSchema: const SchemaObject(properties: {}),
);

class _FakeRepo extends ExternalQueryRepository {
  _FakeRepo() : super(_NoopCodec());
}
class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final services = [_svc(serviceId: 'web_search'), _svc(serviceId: 'weather', name: '天气')];

  group('toProviderTools 动态生成（FC-04）', () {
    test('OpenAI function calling 格式，不硬编码（AC8）', () {
      const adapter = OpenAiToolAdapter();
      final tools = adapter.toProviderTools(services);

      expect(tools, hasLength(2));
      expect(tools.first['type'], 'function');
      final fn = tools.first['function'] as Map;
      // CR-01b：工具名用原始 serviceId（不带 svc_ 前缀，executeToolCall prepend）
      expect(fn['name'], 'web_search', reason: '工具名来自服务动态生成');
      expect(fn['parameters'], contains('type'));
    });

    test('Anthropic tool_use 格式，不硬编码（AC8）', () {
      const adapter = AnthropicToolAdapter();
      final tools = adapter.toProviderTools(services);

      expect(tools, hasLength(2));
      expect(tools.first['name'], 'web_search');
      expect(tools.first['input_schema'], contains('type'));
    });

    test('Local prompt 注入文本，不硬编码（AC8）', () {
      const adapter = LocalToolAdapter();
      final tools = adapter.toProviderTools(services);

      final prompt = tools.first['prompt'] as String;
      expect(prompt, contains('web_search'));
      expect(prompt, contains('weather'));
    });
  });

  group('parseToolCalls（FC-04）', () {
    test('OpenAI tool_calls 解析', () async {
      const adapter = OpenAiToolAdapter();
      final stream = Stream<String>.fromIterable([
        '{"tool_calls":[{"function":{"name":"svc_web_search","arguments":"{\\"query\\":\\"x\\"}"}}]}',
      ]);
      final calls = await adapter.parseToolCalls(
        stream,
        outputSchema: const SchemaObject(properties: {}),
      );
      expect(calls, hasLength(1));
      expect(calls.first.name, 'svc_web_search');
      expect(calls.first.arguments, {'query': 'x'});
    });

    test('Anthropic content[].type==tool_use 解析', () async {
      const adapter = AnthropicToolAdapter();
      final stream = Stream<String>.fromIterable([
        '{"content":[{"type":"tool_use","name":"svc_weather","input":{"city":"北京"}}]}',
      ]);
      final calls = await adapter.parseToolCalls(
        stream,
        outputSchema: const SchemaObject(properties: {}),
      );
      expect(calls, hasLength(1));
      expect(calls.first.name, 'svc_weather');
      expect(calls.first.arguments, {'city': '北京'});
    });

    test('Local 约定 JSON 解析', () async {
      const adapter = LocalToolAdapter();
      final stream = Stream<String>.fromIterable([
        '{"tool":"svc_web_search","arguments":{"query":"flutter"}}',
      ]);
      final calls = await adapter.parseToolCalls(
        stream,
        outputSchema: const SchemaObject(properties: {}),
      );
      expect(calls, hasLength(1));
      expect(calls.first.name, 'svc_web_search');
      expect(calls.first.arguments, {'query': 'flutter'});
    });

    test('无工具调用返回空列表', () async {
      const adapter = OpenAiToolAdapter();
      final stream = Stream<String>.fromIterable(['普通文本回复']);
      final calls = await adapter.parseToolCalls(
        stream,
        outputSchema: const SchemaObject(properties: {}),
      );
      expect(calls, isEmpty);
    });
  });

  group('parseReActStep 判别式（Phase C）', () {
    // 构造判别式 union schema（对齐 assistant_service._buildToolCallSchema）：
    // finish 分支 `{type, text}` + action 分支 `{type, tool, arguments}`。
    final discriminativeSchema = const SchemaUnion([
      SchemaObject(
        properties: {
          'type': SchemaField(SchemaEnum(['finish']), required: true),
          'text': SchemaField(SchemaString(), required: true),
        },
        required: ['type', 'text'],
      ),
      SchemaObject(
        properties: {
          'type': SchemaField(SchemaEnum(['action']), required: true),
          'tool': SchemaField(SchemaEnum(['web_search']), required: true),
          'arguments': SchemaField(
            SchemaObject(
              properties: {
                'query': SchemaField(SchemaString(), required: true),
              },
              required: ['query'],
            ),
            required: true,
          ),
        },
        required: ['type', 'tool', 'arguments'],
      ),
    ]);

    test('type:finish → ReActFinish(提取 text 字段)', () async {
      const adapter = LocalToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable(
            ['{"type":"finish","text":"Nebula 是图数据库"}']),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActFinish>());
      expect((step as ReActFinish).text, 'Nebula 是图数据库');
    });

    test('type:action → ReActAction(解析 tool/arguments)', () async {
      const adapter = LocalToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable([
          '{"type":"action","tool":"web_search","arguments":{"query":"flutter"}}',
        ]),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActAction>());
      final action = step as ReActAction;
      expect(action.calls.single.name, 'web_search');
      expect(action.calls.single.arguments['query'], 'flutter');
    });

    test('垃圾文本（非判别式 JSON）→ ReActInvalid', () async {
      const adapter = LocalToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable(['query:"Nebula"']),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActInvalid>());
    });

    test('action 空参（缺 required query）→ ReActInvalid', () async {
      const adapter = LocalToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable([
          '{"type":"action","tool":"web_search","arguments":{}}',
        ]),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActInvalid>(),
          reason: 'arguments 缺必填 query 应判 invalid，而非空参 action');
    });
  });

  group('parseReActStep 云端原生 fc（Phase 10-B）', () {
    // 复用判别式 union schema（与上 group 相同）。
    final discriminativeSchema = const SchemaUnion([
      SchemaObject(
        properties: {
          'type': SchemaField(SchemaEnum(['finish']), required: true),
          'text': SchemaField(SchemaString(), required: true),
        },
        required: ['type', 'text'],
      ),
      SchemaObject(
        properties: {
          'type': SchemaField(SchemaEnum(['action']), required: true),
          'tool': SchemaField(SchemaEnum(['web_search']), required: true),
          'arguments': SchemaField(
            SchemaObject(
              properties: {
                'query': SchemaField(SchemaString(), required: true),
              },
              required: ['query'],
            ),
            required: true,
          ),
        },
        required: ['type', 'tool', 'arguments'],
      ),
    ]);

    test('OpenAI 原生 tool_calls[] → ReActAction（并行多工具）', () async {
      const adapter = OpenAiToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable([
          '{"tool_calls":['
          '{"function":{"name":"web_search","arguments":"{\\"query\\":\\"AI\\"}"}},'
          '{"function":{"name":"weather","arguments":"{\\"city\\":\\"北京\\"}"}}'
          ']}',
        ]),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActAction>());
      final action = step as ReActAction;
      expect(action.calls, hasLength(2),
          reason: '原生 tool_calls[] 支持并行多工具');
      expect(action.calls[0].name, 'web_search');
      expect(action.calls[1].name, 'weather');
    });

    test('OpenAI 判别式 type:finish → ReActFinish（回退分支）', () async {
      const adapter = OpenAiToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable(
            ['{"type":"finish","text":"Nebula 是图数据库"}']),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActFinish>());
      expect((step as ReActFinish).text, 'Nebula 是图数据库');
    });

    test('Anthropic 原生 content[].tool_use[] → ReActAction（并行多工具）', () async {
      const adapter = AnthropicToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable([
          '{"content":['
          '{"type":"tool_use","id":"t1","name":"web_search","input":{"query":"AI"}},'
          '{"type":"tool_use","id":"t2","name":"weather","input":{"city":"北京"}}'
          ']}',
        ]),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActAction>());
      final action = step as ReActAction;
      expect(action.calls, hasLength(2),
          reason: 'Anthropic tool_use[] 支持并行多工具');
      expect(action.calls[0].name, 'web_search');
      expect(action.calls[1].name, 'weather');
    });

    test('Anthropic 判别式 type:finish → ReActFinish（回退分支）', () async {
      const adapter = AnthropicToolAdapter();
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable(
            ['{"type":"finish","text":"完成"}']),
        outputSchema: discriminativeSchema,
      );
      expect(step, isA<ReActFinish>());
      expect((step as ReActFinish).text, '完成');
    });
  });

  group('formatToolResult（FC-04）', () {
    test('返回 ToolResultMessage 序列化为 tool:<name> result=...', () {
      const adapter = OpenAiToolAdapter();
      final msg = adapter.formatToolResult(
        const ToolCall(name: 'svc_web_search', arguments: {}),
        const ToolResult(name: 'svc_web_search', output: '结果'),
      );
      expect(msg, isA<ToolResultMessage>());
      expect(msg.toChatMessage().content, contains('tool:svc_web_search'));
    });
  });

  group('forProvider 分派（FC-04）', () {
    test('AnthropicRuntime → AnthropicToolAdapter', () {
      final adapter = LLMToolAdapter.forProvider(_FakeAnthropicRuntime());
      expect(adapter, isA<AnthropicToolAdapter>());
    });

    test('LlamadartRuntime（isLocal）→ LocalToolAdapter', () {
      final adapter = LLMToolAdapter.forProvider(_FakeLlamadartRuntime());
      expect(adapter, isA<LocalToolAdapter>());
    });

    test('其余云端（CustomRuntime）→ OpenAiToolAdapter', () {
      final adapter = LLMToolAdapter.forProvider(_FakeCloudRuntime());
      expect(adapter, isA<OpenAiToolAdapter>());
    });
  });
}

class _FakeAnthropicRuntime implements AnthropicRuntime {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _FakeLlamadartRuntime implements LlamadartRuntime {
  @override
  bool get isLocal => true; // LlamadartRuntime 为本地
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _FakeCloudRuntime implements LlmRuntime {
  @override
  bool get isLocal => false;
  @override
  void setTools(List<Map<String, dynamic>> tools) {
    // 云端 runtime 记录 tools（原生 fc），供断言。
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
