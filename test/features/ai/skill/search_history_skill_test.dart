/// SearchHistorySkill 单测（T-A3 / SKILL-04 验收）。
///
/// 纯 FTS5 lexical 检索，不触发 LLM。验证：空 query 降级、正常命中结构、绝不调用
/// ctx.llm（用会抛错的 runtime 反证）、元数据契约。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/ai/skill/search_history_skill.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';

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
    throw StateError('SearchHistorySkill 不应调用 LLM');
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

class _FakeMessagesDao implements MessagesDao {
  final List<MessageSearchResult> search;

  _FakeMessagesDao({this.search = const []});

  @override
  Future<List<MessageSearchResult>> searchByContent(
    String query, {
    String? conversationId,
    int limit = 50,
  }) async => search;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 记录最后一次 searchByContent 收到的 limit，验证钳制（INFO-1）。
class _RecordingMessagesDao implements MessagesDao {
  int? lastLimit;
  final List<MessageSearchResult> search;

  _RecordingMessagesDao({this.search = const []});

  @override
  Future<List<MessageSearchResult>> searchByContent(
    String query, {
    String? conversationId,
    int limit = 50,
  }) async {
    lastLimit = limit;
    return search;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  group('SearchHistorySkill', () {
    test('execute 空 query 应 count=0 且 hits 为空', () async {
      final skill = SearchHistorySkill(messages: _FakeMessagesDao());
      final result = await skill.execute(
        const SkillInput({'query': '   '}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );
      expect(result, isA<SkillSuccess>());
      final value = (result as SkillSuccess).value;
      expect(value['count'], 0);
      expect(value['hits'], isEmpty);
    });

    test('execute 正常 query 应 count>0 且 hits 含预期字段', () async {
      final hits = [
        const MessageSearchResult(
          localId: 'l1',
          conversationId: 'c1',
          senderUid: 7,
          sortKey: 1,
          content: 'hello world',
          snippet: '<b>hello</b> world',
        ),
      ];
      final skill = SearchHistorySkill(
        messages: _FakeMessagesDao(search: hits),
      );
      final result = await skill.execute(
        const SkillInput({'query': 'hello', 'limit': 10}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );
      expect(result, isA<SkillSuccess>());
      final value = (result as SkillSuccess).value;
      expect(value['count'], 1);
      final h = (value['hits'] as List).first as Map;
      expect(h['localId'], 'l1');
      expect(h['conversationId'], 'c1');
      expect(h['snippet'], contains('hello'));
    });

    test('involvesLLM=false 且不触发 ctx.llm（误调即抛）', () async {
      final hits = [
        const MessageSearchResult(
          localId: 'l1',
          conversationId: 'c1',
          senderUid: 7,
          sortKey: 1,
          content: 'hello world',
          snippet: '<b>hello</b>',
        ),
      ];
      final skill = SearchHistorySkill(
        messages: _FakeMessagesDao(search: hits),
      );
      expect(skill.involvesLLM, isFalse);
      // 即便给会抛错的 runtime，执行也不应抛（证明未调用 generate）。
      final result = await skill.execute(
        const SkillInput({'query': 'hello'}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );
      expect(result, isA<SkillSuccess>());
    });

    test('元数据契约：name=SearchHistorySkill, involvesLLM=false', () {
      final skill = SearchHistorySkill(messages: _FakeMessagesDao());
      expect(skill.name, 'SearchHistorySkill');
      expect(skill.version, '1.0.0');
      expect(skill.description, isNotEmpty);
      expect(skill.involvesLLM, isFalse);
    });

    test('execute limit 为负 应 钳制为正值后传给 DAO', () async {
      final dao = _RecordingMessagesDao(
        search: const [
          MessageSearchResult(
            localId: 'l1',
            conversationId: 'c1',
            senderUid: 7,
            sortKey: 1,
            content: 'hello',
            snippet: 'hello',
          ),
        ],
      );
      final skill = SearchHistorySkill(messages: dao);
      final result = await skill.execute(
        const SkillInput({'query': 'hello', 'limit': -5}),
        _ctx(llm: _ThrowingLlmRuntime(), resources: _NoopResourceManager()),
      );
      expect(result, isA<SkillSuccess>());
      // -5 clamp 到 1（下限），而非传入负数触发 SQLite LIMIT -5。
      expect(dao.lastLimit, 1);
    });
  });
}
