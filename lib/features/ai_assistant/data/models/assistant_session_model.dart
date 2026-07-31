import 'package:uuid/uuid.dart';

/// 消息角色（会话消息）。
enum AssistantMessageRole { user, assistant, system }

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

/// AI 助手会话消息 Domain Model（持久化 SSOT）。
class AssistantSessionMessage {
  final String id;
  final String userId;
  final String sessionId;
  final AssistantMessageRole role;
  final String content;
  final int tokenCount;
  final int createdAt;

  const AssistantSessionMessage({
    required this.id,
    required this.userId,
    required this.sessionId,
    required this.role,
    required this.content,
    required this.createdAt,
    this.tokenCount = 0,
  });

  factory AssistantSessionMessage.create({
    required String userId,
    required String sessionId,
    required AssistantMessageRole role,
    required String content,
    int? createdAt,
  }) {
    return AssistantSessionMessage(
      id: const Uuid().v4(),
      userId: userId,
      sessionId: sessionId,
      role: role,
      content: content,
      createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
      tokenCount: _estimateTokens(content),
    );
  }

  /// 估算 token 数（与 AiMessage 同算法，中文 1.5/char + 其他 0.3/char）。
  static int _estimateTokens(String text) => estimateTokens(text);
}

/// 估算 token 数（与 [AssistantSessionMessage._estimateTokens] 同算法）。
///
/// 作为公开顶层函数供上下文管理器/检索器复用，避免重复实现 token 估算。
int estimateTokens(String text) {
  final chineseChars =
      RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]').allMatches(text).length;
  final otherChars = text.length - chineseChars;
  return (chineseChars * 1.5 + otherChars * 0.3).ceil();
}
