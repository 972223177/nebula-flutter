import 'package:uuid/uuid.dart';

/// 消息角色（会话消息）。
enum AssistantMessageRole { user, assistant, system }

/// AI 助手会话消息 Domain Model（持久化 SSOT）。
///
/// 2026-08-15 从 `features/ai_assistant/data/models/assistant_session_model.dart`
/// 拆出下沉至 core：被 core 的 RAG 层（[ContextWindowManager] / [RagRetriever]）
/// 组装/检索上下文时强类型引用；[AssistantSession] / [AssistantPersona] 属
/// feature 业务模型，留在 feature。纯数据模型，仅依赖 uuid（第三方）。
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
      tokenCount: estimateTokens(content),
    );
  }
}

/// 估算 token 数（与 [AssistantSessionMessage.create] 同算法）。
///
/// 作为公开顶层函数供上下文管理器/检索器复用，避免重复实现 token 估算。
int estimateTokens(String text) {
  final chineseChars =
      RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]').allMatches(text).length;
  final otherChars = text.length - chineseChars;
  return (chineseChars * 1.5 + otherChars * 0.3).ceil();
}
