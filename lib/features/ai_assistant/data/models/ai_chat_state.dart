import 'ai_message.dart';

/// AI 助手页面状态（六态 sealed class）。
sealed class AiChatState {
  const AiChatState();
}

/// 恢复历史中（从 SP 反序列化消息）。
class AiRestoring extends AiChatState {
  const AiRestoring();
}

/// 模型加载中。
class AiModelLoading extends AiChatState {
  final String message;
  const AiModelLoading(this.message);
}

/// 欢迎态（模型就绪、无历史消息）。
class AiWelcome extends AiChatState {
  final String characterName;
  final List<String> suggestedQuestions;
  const AiWelcome({
    required this.characterName,
    required this.suggestedQuestions,
  });
}

/// 推理中（流式输出进行中）。
class AiGenerating extends AiChatState {
  final List<AiMessage> messages;
  final String partialText;
  const AiGenerating({
    required this.messages,
    required this.partialText,
  });
}

/// 推理完成（等待用户输入）。
class AiReady extends AiChatState {
  final List<AiMessage> messages;
  const AiReady({required this.messages});
}

/// 错误态。
class AiError extends AiChatState {
  final List<AiMessage> messages;
  final String errorMessage;
  const AiError({
    required this.messages,
    required this.errorMessage,
  });
}
