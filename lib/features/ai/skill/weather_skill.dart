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
  /// WR-08：截断按完整码点（runes），避免切分 surrogate pair 产生悬挂
  /// 高位代理（否则 jsonEncode 抛 FormatException 导致查询静默失败）。
  static String _sanitizeCity(String input) {
    final noControl = input.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
      '',
    );
    final trimmed = noControl.trim();
    return _truncateCodepoints(trimmed, _redactMaxLength);
  }

  /// 脱敏城市名（WR-05）：截断至 [_redactMaxLength]（完整码点），供 tracer / 日志。
  static String _redact(String input) {
    final cut = _truncateCodepoints(input, _redactMaxLength);
    if (cut.length == input.length) return input;
    return '$cut…[truncated ${input.length}]';
  }

  /// 按完整码点截断至 [maxLength]（以 UTF-16 code unit 数计，但保证不断开
  /// surrogate pair）：超长时按 runes 取整码点，避免悬挂高位代理。
  static String _truncateCodepoints(String input, int maxLength) {
    if (input.length <= maxLength) return input;
    final runes = input.runes;
    final cutRunes = runes.take(maxLength).toList();
    return String.fromCharCodes(cutRunes);
  }
}
