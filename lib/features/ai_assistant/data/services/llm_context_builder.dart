import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/features/ai_assistant/prompts/ai_assistant_prompts.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';

/// LLM 上下文构建器：System Prompt 组装 + 消息列表 → LlamaChatMessage[] 转换。
class LlmContextBuilder {
  const LlmContextBuilder();

  /// 构建完整 System Prompt（角色 + 边界 + 天气技能 + 守卫）。
  String buildSystemPrompt(CharacterRole character) {
    return [
      character.systemPrompt,
      AiAssistantPrompts.capabilityBoundary,
      AiAssistantPrompts.weatherSkill,
      AiAssistantPrompts.searchSkill,
      AiAssistantPrompts.antiInjectionGuard,
    ].join('\n\n');
  }

  /// 构建 LLM 推理所需的完整消息上下文。
  ///
  /// [injectedContent] 天气查询结果，非 null 时作为 system 消息注入。
  List<LlamaChatMessage> buildContext({
    required List<AiMessage> messages,
    required CharacterRole character,
    String? injectedContent,
  }) {
    final context = <LlamaChatMessage>[
      LlamaChatMessage.fromText(
        role: LlamaChatRole.system,
        text: buildSystemPrompt(character),
      ),
    ];

    // 天气查询结果注入
    if (injectedContent != null && injectedContent.isNotEmpty) {
      context.add(LlamaChatMessage.fromText(
        role: LlamaChatRole.system,
        text: injectedContent,
      ));
    }

    // 用户/助手消息（system 不入上下文）
    for (final msg in messages.where((m) => m.role != AiMessageRole.system)) {
      final role = msg.role == AiMessageRole.user
          ? LlamaChatRole.user
          : LlamaChatRole.assistant;
      final text = msg.role == AiMessageRole.user
          ? '<user_query>${msg.content}</user_query>'
          : msg.content;
      context.add(LlamaChatMessage.fromText(role: role, text: text));
    }

    return context;
  }
}
