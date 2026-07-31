import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// AI 助手人格化聊天的 LLM 调用载体（T11 Approval 接线）。
///
/// 不是真正执行推理的 Skill——实际流式生成由 [AIAssistantNotifier] 经
/// [ModelManager.generateStream] 驱动。[AssistantLlmSkill] 仅作为审批决策的
/// **元数据载体**：因 [involvesLLM] = true，[Skill.requiresApproval] 默认 true，
/// 首次人格化聊天需经 [ApprovalManager] 弹窗审批，与 Polish/Reply Skill 同源。
///
/// 严格限定在 `features/ai_assistant` 内可见，不向 PolishSkill/ReplySkill 等
/// 非 assistant 模块暴露（W3 架构约束）。
final class AssistantLlmSkill implements Skill {
  const AssistantLlmSkill();

  /// 全局单例（无状态，仅承载元数据）。
  static const AssistantLlmSkill instance = AssistantLlmSkill();

  @override
  String get name => 'assistant_llm';

  @override
  String get id => 'assistant_llm';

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
  SkillCostEstimate get costEstimate => SkillCostEstimate.zero;

  @override
  List<String> get dependencies => const [];

  @override
  SchemaSchema get inputSchema => const SchemaObject(
        properties: {
          'personaId': SchemaField(SchemaString(), required: true),
          'query': SchemaField(SchemaString(), required: true),
        },
      );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
        properties: {
          'reply': SchemaField(SchemaString(), required: true),
        },
      );

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}
