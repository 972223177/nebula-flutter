import 'package:uuid/uuid.dart';

// 2026-08-15：AssistantSessionMessage / AssistantMessageRole / estimateTokens
// 已下沉 core（core/services/llm/rag/assistant_session_message.dart），re-export
// 使既有 feature 消费方（import 本文件拿消息模型）无需逐个改。
export 'package:nebula_flutter/core/services/llm/rag/assistant_session_message.dart'
    show AssistantSessionMessage, AssistantMessageRole, estimateTokens;

/// AI 助手会话 Domain Model。
class AssistantSession {
  final String id;
  final String userId;
  final String personaId; // 关联 persona，空串=默认助手
  final String title;
  final int createdAt;
  final int updatedAt;
  final bool isArchived;

  const AssistantSession({
    required this.id,
    required this.userId,
    this.personaId = '',
    this.title = '',
    required this.createdAt,
    required this.updatedAt,
    this.isArchived = false,
  });

  factory AssistantSession.create({
    required String userId,
    String personaId = '',
    String title = '',
    int? createdAt,
  }) {
    final now = createdAt ?? DateTime.now().millisecondsSinceEpoch;
    return AssistantSession(
      id: const Uuid().v4(),
      userId: userId,
      personaId: personaId,
      title: title,
      createdAt: now,
      updatedAt: now,
    );
  }
}

/// AI 助手人格 Domain Model（用户级，仅 features/ai_assistant 可见）。
class AssistantPersona {
  final String id;
  final String userId;
  final String name;
  final String description;
  final String systemPrompt;
  final String avatarEmoji;
  final int createdAt;
  final bool isBuiltin;
  final int sortOrder;

  /// 该人格的上下文窗口硬上限（token 数）。
  ///
  /// 在 [AiAssistantNotifier] 压缩逻辑中作为窗口上限的"人格侧"约束，
  /// 与运行期加载模型的真实 contextSize 取 min 作为实际压缩阈值。
  /// 默认 2048（与 [CharacterRole.maxTokens] 历史默认值对齐）。
  final int maxTokens;

  const AssistantPersona({
    required this.id,
    required this.userId,
    required this.name,
    this.description = '',
    this.systemPrompt = '',
    this.avatarEmoji = '',
    required this.createdAt,
    this.isBuiltin = false,
    this.sortOrder = 0,
    this.maxTokens = 2048,
  });

  factory AssistantPersona.create({
    required String userId,
    required String name,
    String description = '',
    String systemPrompt = '',
    String avatarEmoji = '',
    bool isBuiltin = false,
    int sortOrder = 0,
    int maxTokens = 2048,
  }) {
    return AssistantPersona(
      id: const Uuid().v4(),
      userId: userId,
      name: name,
      description: description,
      systemPrompt: systemPrompt,
      avatarEmoji: avatarEmoji,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      isBuiltin: isBuiltin,
      sortOrder: sortOrder,
      maxTokens: maxTokens,
    );
  }
}
