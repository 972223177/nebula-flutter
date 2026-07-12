import 'package:llamadart/llamadart.dart';

import '../../../../core/services/llm/model_manager.dart';
import '../models/ai_message.dart';
import '../repositories/ai_chat_history_repo.dart';

/// 上下文自动压缩器。
class ContextCompressor {
  final ModelManager _manager;
  final AiChatHistoryRepo _historyRepo;

  ContextCompressor(this._manager, this._historyRepo);

  /// 检查是否需要压缩，若需要则执行并写回 SP。
  /// [maxTokens] 当前角色的上下文窗口上限。
  Future<void> compressIfNeeded({
    required int maxTokens,
    required int systemPromptTokens,
  }) async {
    final messages = await _historyRepo.loadAll();
    final estimated = _estimateTotal(messages, systemPromptTokens);
    if (estimated <= maxTokens * 0.8) return;

    // 压缩预检：摘要 LLM 自身需要 ~200 tokens
    if (estimated + 200 > maxTokens) {
      await _hardTruncate(messages);
      return;
    }

    try {
      await _softCompress(messages);
    } on Object {
      await _hardTruncate(messages);
    }
  }

  /// 软压缩：调用 LLM 摘要旧消息，保留最近 4 轮。
  Future<void> _softCompress(List<AiMessage> messages) async {
    const keepPairs = 4; // 保留最近 4 对 user/assistant
    if (messages.length <= keepPairs * 2) return;

    final keepFrom = messages.length - keepPairs * 2;
    final oldMessages = messages.sublist(0, keepFrom);
    final recentMessages = messages.sublist(keepFrom);

    final summary = await _summarize(oldMessages);
    final compressed = <AiMessage>[
      AiMessage.create(
        role: AiMessageRole.system,
        content: summary,
      ),
      ...recentMessages,
    ];
    await _historyRepo.saveAll(compressed);
  }

  /// 硬裁剪：直接丢弃旧消息，保留最近 3 轮。
  Future<void> _hardTruncate(List<AiMessage> messages) async {
    const keepPairs = 3;
    if (messages.length <= keepPairs * 2) return;
    final truncated = messages.sublist(messages.length - keepPairs * 2);
    await _historyRepo.saveAll(truncated);
  }

  /// 调用 LLM 生成摘要。
  Future<String> _summarize(List<AiMessage> oldMessages) async {
    final lines = oldMessages
        .where((m) => m.role != AiMessageRole.system)
        .map((m) => '${m.role.name}: ${m.content}')
        .join('\n');
    final prompt = '请用简短的一段中文（不超过200字）总结以下对话：\n\n$lines\n\n总结：';
    final result = await _manager
        .generateStream(
          [LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt)],
          maxTokens: 128,
          temp: 0.3,
        )
        .toList();
    return result.join();
  }

  /// Token 估算（中文 1.5/char + 其他 0.3/char + system prompt）。
  int _estimateTotal(List<AiMessage> messages, int systemTokens) {
    int total = systemTokens;
    for (final m in messages) {
      final chineseChars =
          RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]').allMatches(m.content).length;
      final otherChars = m.content.length - chineseChars;
      total += (chineseChars * 1.5 + otherChars * 0.3).ceil();
    }
    return total;
  }
}
