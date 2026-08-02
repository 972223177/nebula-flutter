/// WebSearchSkill：通过搜索引擎检索网页或新闻（经 Nebula 转发，EXTERNAL-04）。
///
/// 走统一 `ExternalQueryProvider.query('web_search', ...)`（D-04），
/// 不经 direct external/web_search。结果以服务端权威 `formatted` 注入 LLM context，
/// 结构化 `items`（title/snippet/url）供后续消费。
///
/// 数据依赖经构造注入 [ExternalQueryProvider]（Pitfall 5：Skill 构造注入
/// Provider，非 SkillContext.resources）。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 网页搜索 Skill（意图 `'web_search'` → 注册名 `'WebSearchSkill'`）。
class WebSearchSkill extends Skill {
  final ExternalQueryProvider _provider;

  /// 日志 / tracer 中暴露的查询词最大长度（WR-05 脱敏，防敏感原文落盘）。
  static const int _redactMaxLength = 64;

  // ignore: prefer_initializing_formals - 命名参数 + 私有字段，保持公共 API 清晰。
  WebSearchSkill({required ExternalQueryProvider provider}) : _provider = provider;

  @override
  String get name => 'WebSearchSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '通过搜索引擎检索网页或新闻（经 Nebula 转发）';

  @override
  bool get involvesLLM => false;

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'query': SchemaField(SchemaString(), required: true),
      'max_results': SchemaField(SchemaNumber(), description: '最大结果数 1-10 默认 5'),
      'search_type': SchemaField(SchemaEnum(['search', 'news']), description: '默认 search'),
    },
    required: ['query'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'formatted': SchemaField(SchemaString(), required: true),
      // WR-02：items 实际返回 List<Map>（title/snippet/url），声明为 String 会误导
      // 消费方。schema 体系无 List 节点，故用 SchemaObject 描述单条结构化条目，
      // 并在 description 注明「List<Map>」，使 schema 与 execute 返回值类型一致。
      'items': SchemaField(
        SchemaObject(properties: {
          'title': SchemaField(SchemaString()),
          'snippet': SchemaField(SchemaString()),
          'url': SchemaField(SchemaString()),
        }),
        description: '结构化条目列表（List<Map>，每项含 title/snippet/url）',
      ),
    },
    required: ['formatted'],
  );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    // WR-04：调用前对查询词消毒（去控制字符 + 截断），避免注入控制序列
    // 到 call_service（T-09-01 prompt injection 客户端第一道防线；服务端仍有净化）。
    final rawQuery = input.getStringOrNull('query') ?? '';
    final query = _sanitizeQuery(rawQuery);

    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        // WR-05：tracer 记录脱敏后的查询词（截断至 _redactMaxLength），
        // 防敏感原文完整落盘（trace 持久化场景）。
        'query': _redact(query),
        'max_results': input.getOrNull<num>('max_results'),
        'search_type': input.getStringOrNull('search_type'),
      },
    );
    try {
      final result = await _provider.query('web_search', {
        'query': query,
        if (input.getOrNull<num>('max_results') != null)
          'max_results': input.getOrNull<num>('max_results')!.toInt().clamp(1, 10),
        if (input.getStringOrNull('search_type') != null)
          'search_type': input.getStringOrNull('search_type'),
      });
      span.complete({'ok': true});
      return SkillSuccess({'formatted': result.formatted, 'items': result.items});
    } on Exception catch (e) {
      span.fail(e);
      return SkillFailure('搜索失败: $e', e);
    }
  }

  // ═══ 私有 — 输入消毒 / 脱敏 ═══

  /// 消毒查询词：去控制字符 + trim + 长度上限（WR-04）。
  /// 保守策略：不拒绝空查询（由 provider / 服务端兜底），仅净化。
  /// WR-08：截断按完整码点（runes）进行，避免切分 surrogate pair 产生悬挂
  /// 高位代理（否则 jsonEncode 抛 FormatException 导致查询静默失败）。
  static String _sanitizeQuery(String input) {
    final noControl = input.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
      '',
    );
    final trimmed = noControl.trim();
    return _truncateCodepoints(trimmed, _redactMaxLength);
  }

  /// 脱敏查询词（WR-05）：截断至 [_redactMaxLength]（完整码点），供 tracer / 日志。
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
