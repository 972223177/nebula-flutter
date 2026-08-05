import 'dart:async';
import 'dart:convert';

import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';

/// 上下文回复 Skill（包装 [SmartReplyService] 接入 AgentHub）。
///
/// 将 SmartReplyService 的上下文回复能力包装为 Skill 接口，使 SmartReply
/// 经 AgentHub 统一编排入口调用。当前为薄包装：内部委托 SmartReplyService.generate，
/// 后续增强（多轮/工具调用）时可内联 service 逻辑使用 ctx.llm / ctx.resources。
class ContextReplySkill extends Skill {
  final SmartReplyService service;

  ContextReplySkill({required this.service});

  @override
  String get id => 'context_reply';

  @override
  String get name => 'context_reply';

  @override
  String get version => '1.0.0';

  @override
  String get description => '结合聊天上下文，生成多条回复建议';

  @override
  bool get involvesLLM => true;

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;

  @override
  SkillCostEstimate get costEstimate => const SkillCostEstimate(
    tokens: 1024,
    duration: Duration(seconds: 3),
    level: SkillCostLevel.moderate,
  );

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'historyText': SchemaField(
        SchemaString(),
        required: true,
        description: '转写的对话历史文本',
      ),
      'currentInput': SchemaField(
        SchemaString(),
        description: '当前用户输入（可选）',
      ),
      'conversationId': SchemaField(
        SchemaString(),
        description: '会话ID',
      ),
    },
    required: ['historyText'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'candidates_json': SchemaField(
        SchemaString(),
        description: '候选列表 JSON',
      ),
    },
  );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        'historyText_length':
            (input.getStringOrNull('historyText') ?? '').length,
        'currentInput': input.getStringOrNull('currentInput'),
      },
    );
    try {
      final result = await _run(input);
      if (result is SkillSuccess) {
        span.complete({'ok': true});
      } else {
        span.fail((result as SkillFailure).error);
      }
      return result;
    } catch (e) {
      span.fail(e);
      rethrow;
    }
  }

  /// 委托 [SmartReplyService.generate] 流式生成（终态一次性产出）。
  ///
  /// historyText 经 [LlamaChatMessage.fromText] 转回 service 期望的 history 格式
  /// （Notifier 的 [_buildHistory] 产出的就是单条 user 消息承载转写文本）。
  Future<SkillResult> _run(SkillInput input) async {
    final historyText = input.getStringOrNull('historyText') ?? '';
    final currentInput = input.getStringOrNull('currentInput');
    final conversationId = input.getStringOrNull('conversationId') ?? '';

    final history = [
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: historyText),
    ];

    // 在 onDone 时 complete：与原 _startGeneration 行为一致--service.generate
    // 的流在终态 yield 后 close，此时才产出 SkillResult。若流不 close
    // （如测试中 autoClose=false），Skill 不完成，状态停在 warming。
    SmartReplyResult? lastResult;
    final completer = Completer<SkillResult>();
    service
        .generate(
          mode: ReplyMode.contextReply,
          history: history,
          currentInput: currentInput?.isNotEmpty == true ? currentInput : null,
          conversationId: conversationId,
        )
        .listen(
          (result) => lastResult = result,
          onError: (Object e, StackTrace st) {
            if (!completer.isCompleted) {
              completer.complete(
                SkillFailure(
                  '上下文回复生成失败',
                  e is Exception ? e : Exception(e.toString()),
                ),
              );
            }
          },
          onDone: () {
            if (!completer.isCompleted) {
              if (lastResult != null) {
                completer.complete(SkillSuccess({
                  'candidates_json': jsonEncode(
                    lastResult!.candidates
                        .map((c) => {'text': c.text, 'index': c.index})
                        .toList(),
                  ),
                }));
              } else {
                completer.complete(
                  const SkillFailure('上下文回复生成失败：无结果'),
                );
              }
            }
          },
          cancelOnError: true,
        );
    return completer.future;
  }
}
