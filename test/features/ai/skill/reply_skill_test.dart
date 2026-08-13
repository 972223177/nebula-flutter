/// ReplySkill 单测（T-A2 / SKILL-04 验收）。
///
/// 仿 [polish_skill_test] 的 Fake 三件套：捕获式 LlmRuntime + noop ResourceManager
/// + FakeMessagesDao。验证：缺参/无 chat 模型降级、正常生成结构化结果、非法输出
/// 兜底、元数据契约。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/ai/skill/reply_skill.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';

/// 捕获式 LlmRuntime：记录入参 messages 并产出预设 JSON。
class _CaptureLlmRuntime extends LlmRuntime {
  List<ChatMessage>? captured;
  final String output;

  /// 推理来源（决策 3：云端跳过本地 chat 模型校验/加载）。
  /// 本地语义测试（chatModel 校验 / ensureChatLoaded）传 true。
  final bool local;

  /// 本地语义时 [ensureReady] 委托的资源管理器（模拟真实 LlamadartRuntime 契约）。
  final LocalLlmResourceManager? resourceManager;
  _CaptureLlmRuntime(this.output, {this.local = true, this.resourceManager});

  @override
  bool get isLocal => local;

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 决策 3：Skill 内 ensureReady 统一走 runtime 薄委托。本地语义模拟真实
    // LlamadartRuntime 契约——chatModel null 抛 StateError，否则委托资源加载。
    if (!local) return; // 云端 noop
    if (chatModel == null) throw StateError('未配置聊天模型');
    await resourceManager?.ensureChatLoaded(chatModel);
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    captured = messages;
    yield output;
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

/// ResourceManager noop：ensureChatLoaded 不抛，记录入参模型。
class _NoopResourceManager implements LocalLlmResourceManager {
  ModelInfo? ensureChatLoadedArg;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    ensureChatLoadedArg = model;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// MessagesDao Fake：仅实现两检索方法，其余走 noSuchMethod。
class _FakeMessagesDao implements MessagesDao {
  final List<MessageModel> recent;

  _FakeMessagesDao({this.recent = const []});

  @override
  Future<List<MessageModel>> listRecentByConversation(
    String conversationId, {
    int limit = 20,
  }) async => recent.take(limit).toList(growable: false);

  @override
  Future<List<MessageSearchResult>> searchByContent(
    String query, {
    String? conversationId,
    int limit = 50,
  }) async => const <MessageSearchResult>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// MessagesDao Fake：listRecentByConversation 抛异常，验证 Skill 降级（WR-1）。
class _ThrowingMessagesDao implements MessagesDao {
  @override
  Future<List<MessageModel>> listRecentByConversation(
    String conversationId, {
    int limit = 20,
  }) async => throw Exception('db down');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SkillContext _ctx({
  required LlmRuntime llm,
  required LocalLlmResourceManager resources,
  ModelInfo? chatModel,
}) => SkillContext(
  llm: llm,
  tools: const ToolRuntime.noop(),
  resources: resources,
  skills: InMemorySkillRegistry(),
  tracer: const AgentTracer.noop(),
  cancel: const CancellationToken.noop(),
  chatModel: chatModel,
);

final _model = const ModelInfo(
  id: 'm1',
  name: 'test-model',
  sizeBytes: 1,
  quant: 'q4',
  url: 'https://example/model',
);

void main() {
  group('ReplySkill', () {
    test('execute 缺 conversationId 应 SkillFailure', () async {
      final skill = ReplySkill(messages: _FakeMessagesDao());
      final result = await skill.execute(
        const SkillInput({}),
        _ctx(llm: _CaptureLlmRuntime('{}'), resources: _NoopResourceManager()),
      );
      expect(result, isA<SkillFailure>());
      expect(result.error, contains('conversationId'));
    });

    test('execute chatModel 为 null 应 SkillFailure(NO_CHAT_MODEL)', () async {
      final skill = ReplySkill(messages: _FakeMessagesDao());
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1'}),
        _ctx(
          llm: _CaptureLlmRuntime('{}'),
          resources: _NoopResourceManager(),
          chatModel: null,
        ),
      );
      expect(result, isA<SkillFailure>());
      expect(result.error, contains('聊天模型'));
    });

    // Phase 10 优化（2026-08-11）：云端推理（isLocal=false）跳过本地 chat 模型
    // 校验——chatModel 为 null 不失败（云端用网络模型，不需要本地 GGUF）。
    test('execute 云端推理 chatModel null 不应失败（跳过本地校验）', () async {
      final skill = ReplySkill(messages: _FakeMessagesDao());
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1'}),
        _ctx(
          llm: _CaptureLlmRuntime('{"reply":"ok","tone":"casual"}', local: false),
          resources: _NoopResourceManager(),
          chatModel: null,
        ),
      );
      expect(result, isA<SkillSuccess>(),
          reason: '云端推理不需要本地 chat 模型，不应因 chatModel null 失败');
    });

    test('execute 正常 应 SkillSuccess 且 reply 非空，并调用 ensureChatLoaded', () async {
      final dao = _FakeMessagesDao(
        recent: [
          const MessageModel(
            localId: '1',
            conversationId: 'c1',
            senderUid: 1,
            content: '你好',
            clientTs: 1,
          ),
          const MessageModel(
            localId: '2',
            conversationId: 'c1',
            senderUid: 2,
            content: '在吗',
            clientTs: 2,
          ),
        ],
      );
      final res = _NoopResourceManager();
      // 决策 3：Fake runtime 注入 resourceManager，使 ctx.ensureReady → runtime
      // ensureReady 委托 ensureChatLoaded（模拟真实 LlamadartRuntime 契约）。
      final rt = _CaptureLlmRuntime(
        '{"reply":"我来帮你","tone":"casual"}',
        resourceManager: res,
      );
      final skill = ReplySkill(messages: dao);
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1', 'tone': 'casual'}),
        _ctx(llm: rt, resources: res, chatModel: _model),
      );
      expect(result, isA<SkillSuccess>());
      final value = (result as SkillSuccess).value;
      expect(value['reply'], isNotEmpty);

      // 复用同一 chatModel，幂等不重复卸载（经 runtime ensureReady 委托）。
      expect(res.ensureChatLoadedArg, _model);

      // prompt 含最近对话（逆序拼接）。
      expect(rt.captured, isNotNull);
      final prompt = rt.captured!.map((m) => m.content).join('\n');
      expect(prompt, contains('在吗'));
    });

    test('execute 模型输出非法 JSON 应 SkillFailure(解析失败)', () async {
      final skill = ReplySkill(
        messages: _FakeMessagesDao(
          recent: [
            const MessageModel(
              localId: '1',
              conversationId: 'c1',
              senderUid: 1,
              content: 'hi',
              clientTs: 1,
            ),
          ],
        ),
      );
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1'}),
        _ctx(
          llm: _CaptureLlmRuntime('not a json'),
          resources: _NoopResourceManager(),
          chatModel: _model,
        ),
      );
      expect(result, isA<SkillFailure>());
      expect(result.error, contains('解析'));
    });

    test('元数据契约：name/version/description/schemas/involvesLLM', () {
      final skill = ReplySkill(messages: _FakeMessagesDao());
      expect(skill.name, 'ReplySkill');
      expect(skill.version, '1.0.0');
      expect(skill.description, isNotEmpty);
      expect(skill.inputSchema, isA<SchemaObject>());
      expect(skill.outputSchema, isA<SchemaObject>());
      expect(skill.involvesLLM, isTrue);
    });

    test('风险/成本元数据：medium + moderate 非零成本（需审批）', () {
      final skill = ReplySkill(messages: _FakeMessagesDao());
      expect(skill.riskLevel, SkillRiskLevel.medium);
      expect(skill.costEstimate.level, SkillCostLevel.moderate);
      expect(skill.costEstimate.tokens, greaterThan(0));
      // 中风险 Skill 需经 ApprovalManager 决策。
      expect(skill.requiresApproval, isTrue);
    });

    test('execute listRecentByConversation 抛异常 应 降级 SkillFailure(不崩循环)', () async {
      final skill = ReplySkill(messages: _ThrowingMessagesDao());
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1'}),
        _ctx(
          llm: _CaptureLlmRuntime('{}'),
          resources: _NoopResourceManager(),
          chatModel: _model,
        ),
      );
      expect(result, isA<SkillFailure>());
      expect(result.error, contains('回复生成失败'));
    });

    test('execute 历史过长 应 截断保护上下文窗口', () async {
      final long = 'x' * 1000;
      final dao = _FakeMessagesDao(
        recent: List.generate(
          12,
          (i) => MessageModel(
            localId: '$i',
            conversationId: 'c1',
            senderUid: 1,
            content: long,
            clientTs: i,
          ),
        ),
      );
      final rt = _CaptureLlmRuntime('{"reply":"ok","tone":"casual"}');
      final skill = ReplySkill(messages: dao);
      final result = await skill.execute(
        const SkillInput({'conversationId': 'c1'}),
        _ctx(llm: rt, resources: _NoopResourceManager(), chatModel: _model),
      );
      expect(result, isA<SkillSuccess>());
      final userMsg = rt.captured!
          .firstWhere((m) => m.role == 'user')
          .content;
      // 12*1000 字符被截断到 4000 + 省略号，前缀约 6 字符，总长有界。
      expect(userMsg, endsWith('…'));
      expect(userMsg.length, lessThanOrEqualTo(4100));
    });
  });
}
