import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';

/// 输入润色 Skill（Phase 1b，Schema 驱动取代 regex 标签解析）。
///
/// 消除原 [SmartReplyService] 内的 `<R>/<NONE>` 标签泄漏问题：输出结构完全由
/// [outputSchema] → GBNF 强制约束、[SchemaParser] 解析，不再手写字符串匹配。
///
/// 风险等级 [SkillRiskLevel.low]，但因触发 LLM 推理，[Skill.requiresApproval]
/// 经 [involvesLLM] 默认为 true，首次调用需经 [ApprovalManager] 弹窗审批
/// （UI 审批框架见 `approval_manager.dart`）；后续高风险 Skill 沿用同一闸门。
class PolishSkill extends Skill {
  final OutputFilter outputFilter;

  PolishSkill({required this.outputFilter});

  @override
  String get id => 'polish';

  @override
  String get name => 'polish';

  @override
  String get version => '1.0.0';

  @override
  String get description => '优化用户输入的表达（自然/正式/简洁/友好）';

  @override
  bool get involvesLLM => true;

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;

  @override
  SkillCostEstimate get costEstimate => const SkillCostEstimate(
    tokens: 100,
    duration: Duration(seconds: 2),
    level: SkillCostLevel.moderate,
  );

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: {
      'text': SchemaField(SchemaString(), required: true, description: '待润色文本'),
      'style': SchemaField(
        SchemaEnum(['natural', 'formal', 'concise', 'friendly']),
        description: '润色风格',
      ),
    },
    required: ['text'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: {
      'action': SchemaField(
        SchemaEnum(['polish', 'skip']),
        required: true,
        description: '润色动作',
      ),
      'text': SchemaField(SchemaString(), description: '润色后文本'),
      'reason': SchemaField(
        SchemaString(),
        description: '原因(action=skip 或失败时)',
      ),
    },
    required: ['action'],
  );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final span = SkillTracer(ctx.tracer).start(
      name,
      version: version,
      input: {
        'text': input.getStringOrNull('text'),
        'style': input.getStringOrNull('style'),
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
    final text = input.getString('text');
    final style = input.getStringOrNull('style') ?? 'natural';
    final chatModel = ctx.chatModel;
    // Phase 10 优化（2026-08-11）：云端推理（ctx.llm 为 AnthropicRuntime 等，
    // isLocal=false）走网络请求，**不需要**本地 chat 模型——跳过 ensureChatLoaded
    // 本地装载，消除「好几秒模型装载」假象。仅本地推理（LlamadartRuntime）才
    // 需要本地 chat 模型加载。
    if (ctx.llm.isLocal) {
      if (chatModel == null) {
        return const SkillFailure('未配置 chat 模型');
      }
      // 幂等：与 Notifier 加载为同一模型，不重复卸载（LocalLlmResourceManager 内部保证）。
      await ctx.resources.ensureChatLoaded(chatModel);
    }

    final messages = _buildPolishMessages(_styleInstruction(style), text);
    // LlmRuntime.generate 返回分块流，需拼接为完整响应再交给 SchemaParser。
    final stream = ctx.llm.generate(
      messages: messages,
      outputSchema: outputSchema,
      maxTokens: 128,
    );
    final buffer = StringBuffer();
    await for (final chunk in stream) {
      buffer.write(chunk);
    }
    final response = buffer.toString();

    final parsed = SchemaParser.parse(response, outputSchema);
    if (parsed == null) {
      ctx.tracer.trace('polish.schema_mismatch', data: {'response': response});
      return const SkillFailure('润色失败：输出格式无法识别');
    }
    final result = SkillInput(parsed);
    final action = result.getString('action');
    if (action == 'skip') {
      return SkillSuccess({
        'action': 'skip',
        'text': '',
        'reason': result.getStringOrNull('reason'),
      });
    }
    final outText = result.getStringOrNull('text') ?? '';
    // 语义兜底：敏感词 + 长度约束（与 reply 路径一致，避免绕过 OutputFilter）。
    final filtered = await outputFilter.filter(outText);
    final finalText = outputFilter.enforceLength(filtered);
    return SkillSuccess({
      'action': 'polish',
      'text': finalText,
      'reason': result.getStringOrNull('reason'),
    });
  }

  static const Map<String, String> _styleText = {
    'natural': '自然流畅、口语化',
    'formal': '更正式、得体的书面语',
    'concise': '更简洁凝练',
    'friendly': '更亲切友好的语气',
  };

  /// 风格 → 指令短语（保留原 [SmartReplyPrompts] 的风格映射语义）。
  static String _styleInstruction(String style) =>
      _styleText[style] ?? '自然流畅、口语化';

  /// 构造润色提示词。**不使用** `<R>/<NONE>` 标签——结构完全交给 [outputSchema]
  /// → GBNF 强制约束，仅用自然语言指令 + 示例引导弱模型。
  static List<ChatMessage> _buildPolishMessages(
    String styleInstruction,
    String input,
  ) {
    final prompt =
        '''
你是一个输入润色助手。你的任务：优化用户输入的表达，使其$styleInstruction。

【润色是什么】
优化已有文本的语法、用词和表达流畅度，让句子更通顺、更得体。

【润色不是什么】
- 不是续写：不要添加原文没有的句子、问题或新内容。
- 不是扩展：不要补充新的观点或信息。
- 不是翻译：不要改变原文语言。
- 不是改写意图：保持原文想表达的意思不变。

【何时不需要润色】
原文已通顺完整，或原文太短无法判断完整意图时，选择 skip 并说明原因。

【输出要求】
严格按给定 JSON 结构输出（系统强制约束，不要输出多余解释）：
- "action": 需要润色为 "polish"，不需要为 "skip"。
- "text": 润色后文本（action=polish 时）。
- "reason": 无需润色的原因（action=skip 时）。

【示例】
输入：周末去爬山不
输出：{"action":"polish","text":"周末一起去爬山怎么样？"}
输入：我想去日本旅游
输出：{"action":"skip","reason":"原文已通顺完整，无需润色。"}

用户输入：
$input''';
    return [ChatMessage(role: 'user', content: prompt)];
  }
}
