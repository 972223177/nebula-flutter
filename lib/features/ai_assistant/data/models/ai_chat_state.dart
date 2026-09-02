import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';

/// AI 助手页面状态（六态 sealed class）。
sealed class AiChatState {
  const AiChatState();
}

/// 恢复会话的阶段（「正在恢复对话…」到底在做什么——2026-09-01 引入，
/// 供 UI 展示当前步骤，也供恢复超时诊断定位卡住环节）。
enum AiRestoreStep {
  /// 播种/校验内置人格（Drift）。
  seedPersonas,
  /// 准备默认会话（Drift）与内存上下文组件。
  prepareSession,
  /// 加载会话历史消息（Drift）。
  loadHistory,
}

/// 恢复历史中（从 Drift 加载消息）。
///
/// 带 [step] 阶段 + 可选 [detail]：UI 可展示「正在恢复对话…（加载历史）」，
/// 卡住时不再是无信息死转——恢复超时兜底会以 AiError 暴露具体卡在哪个步骤。
class AiRestoring extends AiChatState {
  final AiRestoreStep step;
  final String? detail;

  const AiRestoring({this.step = AiRestoreStep.seedPersonas, this.detail});
}

/// 模型加载中。
class AiModelLoading extends AiChatState {
  final String message;
  const AiModelLoading(this.message);
}

/// 欢迎态（模型就绪、无历史消息）。
class AiWelcome extends AiChatState {
  final String sessionId;
  final String characterName;
  final String characterEmoji;
  final List<String> suggestedQuestions;
  const AiWelcome({
    required this.sessionId,
    required this.characterName,
    required this.characterEmoji,
    required this.suggestedQuestions,
  });
}

/// 推理中（流式输出进行中）。
///
/// **partialText 不在此处** — 改由 [aiAssistantPartialTextProvider]
/// 独立持有（详见 H2 review）。这避免每个流式 chunk 触发 ListView 整体 rebuild。
class AiGenerating extends AiChatState {
  final String sessionId;
  final List<AssistantSessionMessage> messages;
  final AssistantPersona character;
  const AiGenerating({
    required this.sessionId,
    required this.messages,
    required this.character,
  });
}

/// 推理完成（等待用户输入）。
class AiReady extends AiChatState {
  final String sessionId;
  final List<AssistantSessionMessage> messages;
  final AssistantPersona character;
  const AiReady({
    required this.sessionId,
    required this.messages,
    required this.character,
  });
}

/// 错误态引导动作：根据失败原因给用户可操作的引导按钮。
///
/// 进入初始化或发送消息时，模型加载失败按原因区分，引导用户解决而非只报错：
/// - [goToModelSetup]：未配置默认模型 / 模型未下载 → 引导去「设置 → 模型设置」。
/// - [goToAiProviders]：云端推理但未配置 AI Provider → 引导去「设置 → AI 服务」。
/// - [freeUpMemory]：运存不足（[ModelManager.load] 预检拒绝）→ 引导清理运存。
/// - [none]：通用错误，仅显示错误 + 重试。
enum AiErrorGuide { none, goToModelSetup, goToAiProviders, freeUpMemory }

/// 错误态。
class AiError extends AiChatState {
  final String sessionId;
  final List<AssistantSessionMessage> messages;
  final String errorMessage;
  final AssistantPersona character;

  /// 引导动作（[AiErrorGuide.none] 时无引导，仅重试）。
  final AiErrorGuide guide;

  const AiError({
    required this.sessionId,
    required this.messages,
    required this.errorMessage,
    required this.character,
    this.guide = AiErrorGuide.none,
  });
}
