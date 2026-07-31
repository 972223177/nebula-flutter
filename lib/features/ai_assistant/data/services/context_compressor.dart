import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';

/// 上下文自动压缩器（纯函数风格：输入 messages，输出压缩后的新列表）。
///
/// ## 解耦设计
///
/// 原实现耦合 [AiChatHistoryRepo]（saveAll 直写 DB），现改为纯函数风格：
/// - 输入：完整消息列表
/// - 输出：原列表（无需压缩）或压缩后的新列表
/// - 无副作用：调用方决定是否持久化 / 何时持久化
///
/// 调用方（[AiAssistantNotifier]）应在 `_lock.synchronized` 内执行压缩+保存，
/// 与其他写操作串行化，避免 race。
///
/// 模型基于 T7 [AssistantSessionMessage]（[AiMessage] 已废弃）。
class ContextCompressor {
  final ModelManager _manager;

  ContextCompressor(this._manager);

  /// 检查是否需要压缩，若需要则返回压缩后的新列表。
  ///
  /// - [messages] 当前完整消息列表
  /// - [maxTokens] 当前角色的上下文窗口上限
  /// - [systemPromptTokens] system prompt 估算 tokens（由调用方计算）
  /// - [personaId] 当前人格 id，用于给压缩摘要消息定域（IN-04：避免切人格后
  ///   旧人格视角的 system 摘要跨人格残留 / DB 主键互相覆盖）
  ///
  /// 返回：
  /// - 不需压缩 → 原列表（同一引用）
  /// - 硬裁剪 → 后 6 条（keepPairs=3 = 3 对 user/assistant）
  /// - 软压缩 → [system 摘要, ...后 8 条]
  /// - LLM 摘要失败 → 降级为硬裁剪
  Future<List<AssistantSessionMessage>> compressIfNeeded({
    required List<AssistantSessionMessage> messages,
    required int maxTokens,
    required int systemPromptTokens,
    String? personaId,
  }) async {
    final estimated = _estimateTotal(messages, systemPromptTokens);
    if (estimated <= maxTokens * 0.8) return messages;

    // 压缩预检：摘要 LLM 自身需要 ~200 tokens
    if (estimated + 200 > maxTokens) {
      return _hardTruncate(messages);
    }

    try {
      return await _softCompress(messages, personaId: personaId);
    } on Object {
      // 软压缩失败时降级到硬裁剪
      return _hardTruncate(messages);
    }
  }

  /// 软压缩：调用 LLM 摘要旧消息，保留最近 4 轮。
  Future<List<AssistantSessionMessage>> _softCompress(
    List<AssistantSessionMessage> messages, {
    String? personaId,
  }) async {
    const keepPairs = 4; // 保留最近 4 对 user/assistant
    if (messages.length <= keepPairs * 2) return messages;

    final keepFrom = messages.length - keepPairs * 2;
    final oldMessages = messages.sublist(0, keepFrom);
    final recentMessages = messages.sublist(keepFrom);

    final summary = await _summarize(oldMessages);
    // IN-04：摘要 id 按人格定域，切人格后旧人格摘要不会用同一主键覆盖新人格摘要，
    // 也避免把上一人格视角的总结带入新人格上下文。
    final summaryId = personaId == null || personaId.isEmpty
        ? 'system_summary'
        : 'system_summary_$personaId';
    return [
      AssistantSessionMessage(
        id: summaryId,
        // 注：此处 userId/sessionId 暂为空字符串，仅作内存态构造。落库时由
        // AssistantSessionRepo._messageToRow 强制覆写为当前 userId/sessionId，
        // 不会破坏用户级隔离（详见安全审计 P7-T4 范围外观察）。切勿在此直接
        // 写入真实 userId/sessionId 之外的语义值，避免后续误用。
        userId: '',
        sessionId: '',
        role: AssistantMessageRole.system,
        content: summary,
        tokenCount: estimateTokens(summary),
        createdAt: oldMessages.last.createdAt,
      ),
      ...recentMessages,
    ];
  }

  /// 硬裁剪：直接丢弃旧消息，保留最近 3 轮。
  ///
  /// 纯函数：返回新 sublist，不修改原 messages。
  List<AssistantSessionMessage> _hardTruncate(
      List<AssistantSessionMessage> messages) {
    const keepPairs = 3;
    if (messages.length <= keepPairs * 2) return messages;
    return messages.sublist(messages.length - keepPairs * 2);
  }

  /// 调用 LLM 生成摘要。
  Future<String> _summarize(List<AssistantSessionMessage> oldMessages) async {
    final lines = oldMessages
        .where((m) => m.role != AssistantMessageRole.system)
        .map((m) => '${m.role.name}: ${m.content}')
        .join('\n');
    final prompt =
        '请用简短的一段中文（不超过200字）总结以下对话：\n\n$lines\n\n总结：';
    final result = await _manager
        .generateStream(
          [
            LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
          ],
          maxTokens: 128,
          temp: 0.3,
        )
        .toList();
    return result.join();
  }

  /// Token 估算（复用 [estimateTokens] 单一公式 + system prompt 基数）。
  /// IN-01：消除与 [assistant_session_model.dart] 中 token 估算公式的重复实现。
  int _estimateTotal(
      List<AssistantSessionMessage> messages, int systemTokens) {
    int total = systemTokens;
    for (final m in messages) {
      total += estimateTokens(m.content);
    }
    return total;
  }
}
