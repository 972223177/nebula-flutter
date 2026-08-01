import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/features/ai_assistant/prompts/ai_assistant_prompts.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';

/// LLM 上下文构建器：仅负责 System Prompt 组装。
///
/// 消息列表 → [LlamaChatMessage] 的转换由 [AssistantService._toChatMessages]
/// 承担（基于重构后的 [AssistantSessionMessage] 模型），不再在此重复。
class LlmContextBuilder {
  const LlmContextBuilder();

  /// 构建完整 System Prompt（角色 + 边界 + 数学输出 + 天气技能 + 守卫）。
  String buildSystemPrompt(CharacterRole character) {
    return [
      character.systemPrompt,
      AiAssistantPrompts.capabilityBoundary,
      AiAssistantPrompts.mathOutput,
      AiAssistantPrompts.weatherSkill,
      AiAssistantPrompts.searchSkill,
      AiAssistantPrompts.antiInjectionGuard,
    ].join('\n\n');
  }
}
