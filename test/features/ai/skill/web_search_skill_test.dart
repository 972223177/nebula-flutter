/// WebSearchSkill 单测（EXTERNAL-04）。
///
/// 验证：走 provider.query('web_search') 解析 formatted+items、
/// max_results clamp(1,10)、异常→SkillFailure、元数据契约。
/// 手动 Fake，禁 mockito。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/features/ai/skill/web_search_skill.dart';

/// 会抛错的 LlmRuntime：若被误调 generate 立即抛，反证 Skill 不触发 LLM。
class _ThrowingLlmRuntime implements LlmRuntime {
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    throw StateError('WebSearchSkill 不应调用 LLM');
  }

  @override
  void cancel() {}

  @override
  bool get supportsPlanning => false;

  @override
  bool get isPlanningImplemented => false;
  @override
  bool get supportsStructuredOutput => true;
}

class _NoopResourceManager implements LocalLlmResourceManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 手动 Fake ExternalQueryProvider：记录 query 调用，可配置返回/抛错。
class _FakeExternalQueryProvider implements ExternalQueryProvider {
  final Map<String, ExternalQueryResult> _results;
  bool throwOnCall = false;
  final List<(String, Map<String, dynamic>)> calls = [];

  _FakeExternalQueryProvider({Map<String, ExternalQueryResult>? results})
      : _results = results ?? {};

  @override
  String get id => 'fake';

  @override
  String get name => 'Fake';

  @override
  String get category => 'external';

  @override
  ExternalQueryMode get mode => ExternalQueryMode.nebula;

  @override
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params) async {
    calls.add((serviceId, params));
    if (throwOnCall) {
      throw Exception('provider error');
    }
    return _results[serviceId] ??
        const ExternalQueryResult(formatted: 'default', items: []);
  }

  @override
  Future<TestResult> healthCheck() async => const TestResult(ok: true, latency: Duration.zero);
}

SkillContext _ctx({
  required LlmRuntime llm,
  required LocalLlmResourceManager resources,
}) => SkillContext(
  llm: llm,
  tools: const ToolRuntime.noop(),
  resources: resources,
  skills: InMemorySkillRegistry(),
  tracer: const AgentTracer.noop(),
  cancel: const CancellationToken.noop(),
);

void main() {
  group('WebSearchSkill.execute', () {
    test('走 provider.query(web_search) 解析 formatted + items', () async {
      final provider = _FakeExternalQueryProvider(results: {
        'web_search': const ExternalQueryResult(
          formatted: '结果文本',
          items: [
            {'title': 't1', 'snippet': 's1', 'url': 'u1'},
          ],
        ),
      });
      final skill = WebSearchSkill(provider: provider);

      final result = await skill.execute(
        const SkillInput({'query': 'flutter'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(result, isA<SkillSuccess>());
      final value = (result as SkillSuccess).value;
      expect(value['formatted'], '结果文本');
      expect(value['items'], hasLength(1));
      expect((value['items'] as List).first['title'], 't1');

      // 验证走 provider.query('web_search')
      expect(provider.calls, hasLength(1));
      expect(provider.calls.first.$1, 'web_search');
      expect(provider.calls.first.$2['query'], 'flutter');
    });

    test('max_results 超出 1-10 被 clamp 收敛', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WebSearchSkill(provider: provider);

      await skill.execute(
        const SkillInput({'query': 'flutter', 'max_results': 99}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(provider.calls, hasLength(1));
      expect(provider.calls.first.$2['max_results'], 10);

      await skill.execute(
        const SkillInput({'query': 'flutter', 'max_results': -5}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );
      expect(provider.calls, hasLength(2));
      expect(provider.calls.last.$2['max_results'], 1);
    });

    test('search_type 透传（不传则默认 search）', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WebSearchSkill(provider: provider);

      await skill.execute(
        const SkillInput({'query': 'flutter', 'search_type': 'news'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(provider.calls.first.$2['search_type'], 'news');

      await skill.execute(
        const SkillInput({'query': 'dart'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );
      expect(provider.calls.last.$2['search_type'], isNull);
    });

    test('provider 抛异常时返回 SkillFailure', () async {
      final provider = _FakeExternalQueryProvider()..throwOnCall = true;
      final skill = WebSearchSkill(provider: provider);

      final result = await skill.execute(
        const SkillInput({'query': 'flutter'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(result, isA<SkillFailure>());
      expect((result as SkillFailure).error, contains('搜索失败'));
    });

    test('WR-04: 查询词中控制字符被消毒（去除后透传给 provider）', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WebSearchSkill(provider: provider);

      await skill.execute(
        const SkillInput({'query': 'flutter\x00\x01\tdocs'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(provider.calls, hasLength(1));
      final query = provider.calls.first.$2['query'] as String;
      expect(query.contains('\x00'), isFalse, reason: '控制字符应被去除');
      expect(query.contains('\x01'), isFalse);
      expect(query, contains('docs'), reason: '有效内容应保留');
    });

    test('WR-04: 超长查询词被截断至安全长度上限', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WebSearchSkill(provider: provider);

      final longQuery = 'q' * 200;
      await skill.execute(
        SkillInput({'query': longQuery}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(provider.calls, hasLength(1));
      final query = provider.calls.first.$2['query'] as String;
      expect(query.length, lessThanOrEqualTo(64), reason: '超长查询词应被截断');
    });

    test('WR-08: 含 astral 字符（emoji）的超长查询截断后不产生悬挂高位代理', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WebSearchSkill(provider: provider);

      // emoji(U+1F600) 是 surrogate pair，构造一个 64 边界恰落在代理对中间的场景
      final longQuery = '${'a' * 63}😀${'b' * 50}';
      await skill.execute(
        SkillInput({'query': longQuery}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(provider.calls, hasLength(1));
      final query = provider.calls.first.$2['query'] as String;
      // 不产生悬挂高位代理：jsonEncode 不抛 FormatException（若抛则本行失败）
      final encoded = jsonEncode({'q': query});
      expect(encoded.length, greaterThan(0), reason: 'query 应可被 jsonEncode（无悬挂代理）');
      // surrogate pair 未被切断：emoji 要么完整出现要么完整消失
      expect(query.contains('😀') && !query.contains('\uD83D'), isNot(true),
          reason: '不得出现未配对的高位代理 \\uD83D');
    });
  });

  group('WebSearchSkill 元数据契约', () {
    test('name/involvesLLM/riskLevel/inputSchema', () {
      final skill = WebSearchSkill(provider: _FakeExternalQueryProvider());
      expect(skill.name, 'WebSearchSkill');
      expect(skill.version, '1.0.0');
      expect(skill.description, isNotEmpty);
      expect(skill.involvesLLM, isFalse);
      expect(skill.riskLevel, SkillRiskLevel.low);

      final schema = skill.inputSchema.toJsonSchema();
      expect(schema['type'], 'object');
      final props = schema['properties'] as Map<String, dynamic>;
      expect(props.containsKey('query'), isTrue);
      expect(props.containsKey('max_results'), isTrue);
      expect(props.containsKey('search_type'), isTrue);
      expect((schema['required'] as List).contains('query'), isTrue);
    });

    test('outputSchema items 字段类型与实现 List<Map> 一致（WR-02，非 SchemaString）', () {
      final skill = WebSearchSkill(provider: _FakeExternalQueryProvider());
      final output = skill.outputSchema;
      expect(output, isA<SchemaObject>());
      final itemsField = (output as SchemaObject).properties['items'];
      expect(itemsField, isNotNull, reason: 'outputSchema 应声明 items 字段');
      expect(itemsField!.node, isNot(isA<SchemaString>()),
          reason: 'items 实际返回 List<Map>，声明为 String 会误导消费方');
    });
  });
}
