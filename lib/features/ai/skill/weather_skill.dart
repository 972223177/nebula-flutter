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

  /// 日志 / tracer 中暴露的城市名最大长度（WR-05 脱敏）。
  static const int _redactMaxLength = 64;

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
    // WR-04：调用前对城市名消毒（去控制字符 + 截断），防注入控制序列到 call_service。
    final rawCity = input.getStringOrNull('city') ?? '';
    final city = _sanitizeCity(rawCity);

    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        // WR-05：tracer 记录脱敏后的城市名（截断），防敏感原文完整落盘。
        'city': _redact(city),
      },
    );
    try {
      final result = await _provider.query('weather', {
        'city': city,
      });
      span.complete({'ok': true});
      // Pitfall 2: weather 仅 formatted，无 items
      return SkillSuccess({'formatted': result.formatted});
    } on Exception catch (e) {
      span.fail(e);
      return SkillFailure('天气查询失败: $e', e);
    }
  }

  // ═══ 私有 — 输入消毒 / 脱敏 ═══

  /// 消毒城市名：去控制字符 + trim + 长度上限（WR-04）。
  static String _sanitizeCity(String input) {
    final noControl = input.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
      '',
    );
    final trimmed = noControl.trim();
    return trimmed.length > _redactMaxLength
        ? trimmed.substring(0, _redactMaxLength)
        : trimmed;
  }

  /// 脱敏城市名（WR-05）：截断至 [_redactMaxLength]，供 tracer / 日志使用。
  static String _redact(String input) {
    if (input.length <= _redactMaxLength) return input;
    return '${input.substring(0, _redactMaxLength)}…[truncated ${input.length}]';
  }
}
