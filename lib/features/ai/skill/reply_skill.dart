/// ReplySkill：结合最近聊天上下文，生成一条自然回复建议（Phase 3）。
///
/// 数据依赖经构造注入 [MessagesDao]（对齐 [PolishSkill] 注入 [OutputFilter] 的
/// 惯用法），不扩展 [ToolRuntime]。LLM 调用走 [SkillContext.llm]，chat 模型复用
/// [SkillContext.chatModel] + [LocalLlmResourceManager.ensureChatLoaded] 保证幂等。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';

/// 生成聊天回复建议的 Skill（意图 `'reply'` → 注册名 `'ReplySkill'`，须大写以命中
/// [SkillRegistry._defaultIntentMap]）。
class ReplySkill extends Skill {
  final MessagesDao _messages;

  ReplySkill({required this._messages});

  @override
  String get name => 'ReplySkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '结合最近聊天上下文，生成一条自然回复建议';

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'conversationId': SchemaField(
        SchemaString(),
        description: '会话ID',
        required: true,
      ),
      'draft': SchemaField(SchemaString(), description: '用户已有草稿（可选）'),
      'tone': SchemaField(
        SchemaEnum(['casual', 'formal', 'neutral']),
        description: '语气',
      ),
    },
    required: ['conversationId'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'reply': SchemaField(SchemaString(), required: true),
      'tone': SchemaField(SchemaString()),
    },
    required: ['reply'],
  );

  @override
  bool get involvesLLM => true;

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.medium;

  @override
  SkillCostEstimate get costEstimate =>
      // 预执行静态估值：含至多 12 条历史（截断至 4000 字符）+ 输出 256 tokens，
      // 取保守上限供 Agent 调度/护栏参考，非精确计量。
      const SkillCostEstimate(
        tokens: 1024,
        duration: Duration(seconds: 3),
        level: SkillCostLevel.moderate,
      );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        'conversationId': input.getStringOrNull('conversationId'),
        'tone': input.getStringOrNull('tone'),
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
    final convId = input.getStringOrNull('conversationId');
    if (convId == null || convId.isEmpty) {
      return const SkillFailure('conversationId 必填');
    }
    final chat = ctx.chatModel;
    // Phase 10 优化（2026-08-11）：云端推理（ctx.llm.isLocal=false）走网络请求，
    // 不需要本地 chat 模型——跳过 ensureChatLoaded 本地装载。仅本地推理需要。
    if (ctx.llm.isLocal && chat == null) {
      return const SkillFailure('未配置聊天模型');
    }
    try {
      if (ctx.llm.isLocal) {
        // 复用 Notifier 已加载/将要加载的同一 chat 模型，保证幂等、不重复卸载。
        // 此处 chat 非空：前面已判 `ctx.llm.isLocal && chat == null` 时返回。
        await ctx.resources.ensureChatLoaded(chat!);
      }

      final history = await _messages.listRecentByConversation(
        convId,
        limit: 12,
      );
      // 仅限条数不限总长：超长单条/连续长文会撑爆本地模型上下文窗口。
      // 端侧安全，仍截断保护窗口（未来跨进程/云端模型场景亦防 prompt 注入与超窗）。
      var recent = history.reversed.map((m) => m.content).join('\n');
      if (recent.length > 4000) {
        recent = '${recent.substring(0, 4000)}…';
      }
      final tone = input.getStringOrNull('tone') ?? 'casual';

      final msgs = [
        ChatMessage(
          role: 'system',
          content: '你是聊天回复助手，依据上下文生成一条$tone语气回复，只输出 JSON。',
        ),
        ChatMessage(role: 'user', content: '最近对话:\n$recent'),
      ];

      final buf = StringBuffer();
      await for (final chunk in ctx.llm.generate(
        messages: msgs,
        outputSchema: outputSchema,
        maxTokens: 256,
        temp: 0.7,
        penalty: 1.2,
      )) {
        buf.write(chunk);
      }

      final parsed = SchemaParser.parse(buf.toString(), outputSchema);
      if (parsed == null) {
        return const SkillFailure('模型输出无法解析为结构化结果');
      }
      return SkillSuccess(parsed);
      // 资源加载 / DAO / 生成等异常降级为 SkillFailure，避免穿透 Executor 崩 agent 循环；
      // 取消(StateError 属 Error)不在此捕获，原样上浮。
    } on Exception catch (e) {
      return SkillFailure('回复生成失败', e);
    }
  }
}
