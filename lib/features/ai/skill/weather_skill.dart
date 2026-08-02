/// WeatherSkill：查询城市天气（经 Nebula 转发，EXTERNAL-05 / Pitfall 2）。
///
/// 走统一 `ExternalQueryProvider.query('weather', ...)`（D-04），
/// 不经 direct external/query_weather。结果以服务端权威 `formatted` 注入
/// LLM context；**无 items**（Pitfall 2：weather 服务仅返回 formatted）。
///
/// 数据依赖经构造注入 [ExternalQueryProvider]（Pitfall 5）。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 天气查询 Skill（意图 `'weather'` → 注册名 `'WeatherSkill'`）。
class WeatherSkill extends Skill {
  final ExternalQueryProvider _provider;

  // ignore: prefer_initializing_formals - 命名参数 + 私有字段，保持公共 API 清晰。
  WeatherSkill({required ExternalQueryProvider provider}) : _provider = provider;

  @override
  String get name => 'WeatherSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '查询城市天气（经 Nebula 转发）';

  @override
  bool get involvesLLM => false;

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'city': SchemaField(SchemaString(), required: true),
    },
    required: ['city'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'formatted': SchemaField(SchemaString(), required: true),
    },
    required: ['formatted'],
  );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        'city': input.getStringOrNull('city'),
      },
    );
    try {
      final result = await _provider.query('weather', {
        'city': input.getString('city'),
      });
      span.complete({'ok': true});
      // Pitfall 2: weather 仅 formatted，无 items
      return SkillSuccess({'formatted': result.formatted});
    } on Exception catch (e) {
      span.fail(e);
      return SkillFailure('天气查询失败: $e', e);
    }
  }
}
