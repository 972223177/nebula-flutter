/// SearchHistorySkill：在消息历史中检索与查询相关的消息（FTS5 全文，Phase 3）。
///
/// Phase 3 版本为纯 lexical（FTS5），不依赖 embedder/向量召回（语义向量召回留待
/// Phase 6 消息向量化）。数据依赖经构造注入 [MessagesDao]，不扩展 [ToolRuntime]。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';

/// 检索历史消息的 Skill（意图 `'search_history'` → 注册名 `'SearchHistorySkill'`，
/// 须大写以命中 [SkillRegistry._defaultIntentMap]）。
class SearchHistorySkill extends Skill {
  final MessagesDao _messages;

  SearchHistorySkill({required this._messages});

  @override
  String get name => 'SearchHistorySkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '在消息历史中检索与查询相关的消息（FTS5 全文）';

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'query': SchemaField(SchemaString(), required: true),
      'conversationId': SchemaField(SchemaString(), description: '限定会话（可选）'),
      'limit': SchemaField(SchemaNumber(), description: '最多条数，默认 20'),
    },
    required: ['query'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'count': SchemaField(SchemaNumber(), required: true),
      'hits': SchemaField(
        SchemaString(),
        description: '命中列表（由代码构建，schema 仅契约标记）',
      ),
    },
    required: ['count'],
  );

  @override
  bool get involvesLLM => false;

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        'query': input.getStringOrNull('query'),
        'conversationId': input.getStringOrNull('conversationId'),
      },
    );
    try {
      final result = await _run(input, ctx);
      if (result is SkillSuccess) {
        span.complete({'ok': true});
      } else {
        // WR-06：业务失败（SkillFailure）显式标红，使调试页 trace 与实际失败一致。
        span.fail((result as SkillFailure).error);
      }
      return result;
    } catch (e) {
      span.fail(e);
      rethrow;
    }
  }

  Future<SkillResult> _run(SkillInput input, SkillContext ctx) async {
    final query = input.getStringOrNull('query') ?? '';
    if (query.trim().isEmpty) {
      return const SkillSuccess({'count': 0, 'hits': <Map<String, dynamic>>[]});
    }
    final convId = input.getStringOrNull('conversationId');
    final limit = (input.getOrNull<num>('limit') ?? 20).toInt().clamp(1, 200);

    final results = await _messages.searchByContent(
      query,
      conversationId: convId,
      limit: limit,
    );

    final hits = results
        .map(
          (r) => <String, dynamic>{
            'localId': r.localId,
            'conversationId': r.conversationId,
            'senderUid': r.senderUid,
            'content': r.content,
            'snippet': r.snippet,
          },
        )
        .toList(growable: false);

    return SkillSuccess({'count': hits.length, 'hits': hits});
  }
}
