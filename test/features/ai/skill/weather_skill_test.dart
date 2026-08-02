/// WeatherSkill 单测（EXTERNAL-05 / Pitfall 2）。
///
/// 验证：走 provider.query('weather') 解析仅 formatted（items 为空）、
/// 异常→SkillFailure、元数据契约。
/// 手动 Fake，禁 mockito。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/features/ai/skill/weather_skill.dart';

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
    throw StateError('WeatherSkill 不应调用 LLM');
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
  bool throwOnCall = false;
  final List<(String, Map<String, dynamic>)> calls = [];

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
    // weather 无 items（Pitfall 2）
    return const ExternalQueryResult(formatted: '北京 晴 25°C');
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
  group('WeatherSkill.execute', () {
    test('走 provider.query(weather) 解析 formatted（items 为空）', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WeatherSkill(provider: provider);

      final result = await skill.execute(
        const SkillInput({'city': '北京'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(result, isA<SkillSuccess>());
      final value = (result as SkillSuccess).value;
      expect(value['formatted'], '北京 晴 25°C');
      // Pitfall 2: weather 无 items
      expect(value.containsKey('items'), isFalse);

      // 验证走 provider.query('weather')
      expect(provider.calls, hasLength(1));
      expect(provider.calls.first.$1, 'weather');
      expect(provider.calls.first.$2['city'], '北京');
    });

    test('provider 抛异常时返回 SkillFailure', () async {
      final provider = _FakeExternalQueryProvider()..throwOnCall = true;
      final skill = WeatherSkill(provider: provider);

      final result = await skill.execute(
        const SkillInput({'city': '北京'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(result, isA<SkillFailure>());
      expect((result as SkillFailure).error, contains('天气查询失败'));
    });

    test('WR-04: 城市名中控制字符被消毒（去除后透传给 provider）', () async {
      final provider = _FakeExternalQueryProvider();
      final skill = WeatherSkill(provider: provider);

      await skill.execute(
        const SkillInput({'city': '北京\x00\x01市'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );

      expect(provider.calls, hasLength(1));
      final city = provider.calls.first.$2['city'] as String;
      expect(city.contains('\x00'), isFalse, reason: '控制字符应被去除');
      expect(city.contains('\x01'), isFalse);
      expect(city, contains('市'), reason: '有效内容应保留');
    });
  });

  group('WeatherSkill 元数据契约', () {
    test('name/involvesLLM/riskLevel/inputSchema', () {
      final skill = WeatherSkill(provider: _FakeExternalQueryProvider());
      expect(skill.name, 'WeatherSkill');
      expect(skill.version, '1.0.0');
      expect(skill.description, isNotEmpty);
      expect(skill.involvesLLM, isFalse);
      expect(skill.riskLevel, SkillRiskLevel.low);

      final schema = skill.inputSchema.toJsonSchema();
      expect(schema['type'], 'object');
      final props = schema['properties'] as Map<String, dynamic>;
      expect(props.containsKey('city'), isTrue);
      expect((schema['required'] as List).contains('city'), isTrue);
    });
  });
}
