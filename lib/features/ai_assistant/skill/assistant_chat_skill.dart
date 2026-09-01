/// AI 助手人格化聊天流式 Skill（7.5b）。
///
/// 真正执行流式推理的 Skill：经 [AssistantService.buildRequest] 构造上下文 ->
/// [ModelManager.generateStream] 流式生成 -> yield [SkillTokenEvent] 逐个 ->
/// yield [SkillDoneEvent] 携带完整回复。
///
/// 取代旧空壳 Skill（仅作审批元数据载体，D-13）。
///
/// 本文件为纯 Dart，**不 import package:flutter**，保证可在无 Flutter 依赖的
/// 测试文件独立 mock。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';

/// AI 助手人格化聊天流式 Skill。
///
/// 构造注入 [AssistantService] + [ModelManager]，以及运行期所需的 [sessionId]
/// 和 [personaGetter]（由 Notifier 在构造时注入当前值/函数引用）。
///
/// 设计决策（D-05）：放在 `features/ai_assistant/skill/` 而非 `core/`，
/// 因为此 Skill 仅 AI 助手使用，属 feature 专属（memory 86983710）。
final class AssistantChatSkill implements Skill {
  /// 构造注入。
  ///
  /// [service] 上下文构建服务（RAG + 窗口 + 工具回填）。
  /// [modelManager] 端侧推理引擎（流式生成）。
  /// [sessionId] 当前会话 ID。
  /// [personaGetter] 当前人格 getter（Notifier 持有，构造时注入函数引用，
  ///   避免在 Skill 内部硬编码人格查找逻辑）。
  AssistantChatSkill({
    required this.service,
    required this.modelManager,
    required this.sessionId,
    required this.personaGetter,
  });

  /// 上下文构建服务（RAG + 窗口 + 工具回填）。
  final AssistantService service;

  /// 端侧推理引擎（流式生成）。
  final ModelManager modelManager;

  /// 当前会话 ID。
  final String sessionId;

  /// 当前人格 getter（Notifier 持有，构造时注入函数引用）。
  final AssistantPersona Function() personaGetter;

  // ---- Skill 元数据 ----

  @override
  String get name => 'assistant_chat';

  @override
  String get id => 'assistant_chat';

  @override
  String get version => '1.0.0';

  @override
  String get description => 'AI 助手人格化聊天（端侧模型流式生成）';

  @override
  bool get involvesLLM => true;

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;

  @override
  bool get requiresApproval => true;

  @override
  bool get isStreaming => true;

  @override
  SkillCostEstimate get costEstimate => const SkillCostEstimate(
        tokens: 512,
        duration: Duration(seconds: 3),
        level: SkillCostLevel.moderate,
      );

  @override
  List<String> get dependencies => const [];

  @override
  SchemaSchema get inputSchema => const SchemaObject(
        properties: {
          'personaId': SchemaField(
            SchemaString(),
            description: '人格 ID',
            required: true,
          ),
          'query': SchemaField(
            SchemaString(),
            description: '用户消息',
            required: true,
          ),
        },
        required: ['personaId', 'query'],
      );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
        properties: {
          'reply': SchemaField(
            SchemaString(),
            description: '助手完整回复',
            required: true,
          ),
        },
        required: ['reply'],
      );

  // ---- 流式执行 ----

  /// 流式执行：buildRequest -> generateStream -> yield SkillTokenEvent -> yield SkillDoneEvent。
  ///
  /// 每次接收 chunk 前检查取消令牌（T-7.5b-03 DoS 缓解），
  /// 已取消时立即抛异常中断生成。
  @override
  Stream<SkillEvent> executeStream(SkillInput input, SkillContext ctx) async* {
    final persona = personaGetter();
    final query = input.getString('query');

    // Phase 10 CR-01 修复：当 ReAct 依赖已装配（service.isReactEnabled）时，
    // 走动态能力 ReAct 管线（LLM 自主调用 svc_* 服务），而非 legacy
    // buildRequest + generateStream 文本路径。ReAct 循环天然非流式
    // （需等工具调用收敛），故产出单 token + SkillDoneEvent。
    if (service.isReactEnabled) {
      ctx.tracer.trace('assistant_chat.react.start', data: {'personaId': persona.id});
      // ReAct 流式 + 取消（Phase 10 重构）：逐 chunk 产出 token（流式打字），
      // 每 chunk/每轮检查 ctx.cancel（stopGeneration 语义）。工具调用轮无 token。
      // 传入 ctx.tracer 使 ReAct 的 react.turn/tool_call/max_turns 埋点经
      // SkillContext.tracer（与 Executor 同源），而非 AssistantService 私有 tracer。
      // 传入 persona：把人格 systemPrompt 桥接进 ReAct 消息（槽 0），
      // 使内置人格说话方式在工具管线中同样生效。
      final buffer = StringBuffer();
      await for (final chunk in service.processMessageStream(
        query,
        persona: persona,
        cancelToken: ctx.cancel,
        reactTracer: ctx.tracer,
      )) {
        ctx.cancel.throwIfCanceled();
        buffer.write(chunk);
        yield SkillTokenEvent(chunk);
      }
      ctx.tracer.trace('assistant_chat.react.done');
      yield SkillDoneEvent(SkillSuccess({
        'reply': buffer.toString(),
        'personaId': persona.id,
      }));
      return;
    }

    // 1. 构建推理上下文（RAG + 窗口 + 人格提示）
    final request = await service.buildRequest(
      sessionId: sessionId,
      persona: persona,
      userQuery: query,
      maxTokens: persona.maxTokens,
    );

    // 7.5c：Tracer 打点（generate.start，经 ctx.tracer 统一链路）
    ctx.tracer.trace('assistant_chat.generate.start', data: {
      'personaId': persona.id,
      'maxTokens': persona.maxTokens,
    });

    // 2. 流式生成：逐 chunk 产出 SkillTokenEvent
    final fullText = StringBuffer();
    final stream = modelManager.generateStream(
      request.messages,
      maxTokens: persona.maxTokens,
      temp: 0.7,
    );

    await for (final chunk in stream) {
      // T-7.5b-03：每次 chunk 前检查取消，避免已取消仍跑完整个生成
      ctx.cancel.throwIfCanceled();
      fullText.write(chunk);
      yield SkillTokenEvent(chunk);
    }

    // 7.5c：Tracer 打点（generate.done）
    ctx.tracer.trace('assistant_chat.generate.done');

    // 3. 流结束：产出最终结果
    var reply = fullText.toString();
    // CR-03：本地弱模型可能复述 persona systemPrompt 原文（「【人设】…」），
    // legacy 文本路径无判别式约束，需与 ReAct 路径同样后验检测。区域标准化：
    // 先尝试剥离 system 区域恢复真实回答，剥离后为空才降级提示。
    // CR-05：终检基准用「实际注入的完整 system」而非 raw persona.systemPrompt。
    final builtSystemPrompt = AssistantService.systemPromptFor(persona);
    if (AssistantService.isSystemPromptLeak(reply, builtSystemPrompt) ||
        AssistantService.containsSystemPromptSections(
          reply,
          builtSystemPrompt,
        )) {
      final restored = AssistantService.stripSystemPromptLeak(
        reply,
        builtSystemPrompt,
      );
      reply = (restored != null && restored.isNotEmpty)
          ? restored
          : '（检测到系统提示被复述，请重新发送或稍后再试）';
    }
    yield SkillDoneEvent(SkillSuccess({
      'reply': reply,
      'personaId': persona.id,
    }));
  }

  /// 非流式回退：调 [executeStream] 取末尾 [SkillDoneEvent] 的 result。
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    SkillResult? result;
    await for (final event in executeStream(input, ctx)) {
      if (event is SkillDoneEvent) {
        result = event.result;
      }
    }
    return result ?? const SkillFailure('executeStream 未产出结果');
  }
}
