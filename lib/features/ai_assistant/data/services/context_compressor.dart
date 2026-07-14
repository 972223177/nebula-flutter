import 'package:llamadart/llamadart.dart';

import '../../../../core/services/llm/model_manager.dart';
import '../models/ai_message.dart';

/// 上下文自动压缩器（纯函数风格：输入 messages，输出压缩后的新列表）。
///
/// ## 解耦设计
///
/// 原实现耦合 [AiChatHistoryRepo]（saveAll 直写 DB），导致：
/// 1. Repository 反向被 Service 依赖（违反分层）
/// 2. Compressor fire-and-forget 调用时与 notifier 其他操作（clearHistory
///    等）并发，可能把已清空的列表又写回
///
/// 现改为纯函数风格：
/// - 输入：完整消息列表
/// - 输出：原列表（无需压缩）或压缩后的新列表
/// - 无副作用：调用方决定是否持久化 / 何时持久化
///
/// 调用方（[AiAssistantNotifier]）应在 `_lock.synchronized` 内执行压缩+保存，
/// 与其他写操作串行化，避免 race。
class ContextCompressor {
  final ModelManager _manager;

  ContextCompressor(this._manager);

  /// 检查是否需要压缩，若需要则返回压缩后的新列表。
  ///
  /// - [messages] 当前完整消息列表
  /// - [maxTokens] 当前角色的上下文窗口上限
  /// - [systemPromptTokens] system prompt 估算 tokens（由调用方计算）
  ///
  /// 返回：
  /// - 不需压缩 → 原列表（同一引用）
  /// - 硬裁剪 → 后 6 条（keepPairs=3 = 3 对 user/assistant）
  /// - 软压缩 → [system 摘要, ...后 8 条]
  /// - LLM 摘要失败 → 降级为硬裁剪
  Future<List<AiMessage>> compressIfNeeded({
    required List<AiMessage> messages,
    required int maxTokens,
    required int systemPromptTokens,
  }) async {
    final estimated = _estimateTotal(messages, systemPromptTokens);
    if (estimated <= maxTokens * 0.8) return messages;

    // 压缩预检：摘要 LLM 自身需要 ~200 tokens
    if (estimated + 200 > maxTokens) {
      return _hardTruncate(messages);
    }

    try {
      return await _softCompress(messages);
    } on Object {
      // 软压缩失败时降级到硬裁剪
      return _hardTruncate(messages);
    }
  }

  /// 软压缩：调用 LLM 摘要旧消息，保留最近 4 轮。
  Future<List<AiMessage>> _softCompress(List<AiMessage> messages) async {
    const keepPairs = 4; // 保留最近 4 对 user/assistant
    if (messages.length <= keepPairs * 2) return messages;

    final keepFrom = messages.length - keepPairs * 2;
    final oldMessages = messages.sublist(0, keepFrom);
    final recentMessages = messages.sublist(keepFrom);

    final summary = await _summarize(oldMessages);
    return [
      AiMessage.create(
        role: AiMessageRole.system,
        content: summary,
      ),
      ...recentMessages,
    ];
  }

  /// 硬裁剪：直接丢弃旧消息，保留最近 3 轮。
  ///
  /// 纯函数：返回新 sublist，不修改原 messages。
  List<AiMessage> _hardTruncate(List<AiMessage> messages) {
    const keepPairs = 3;
    if (messages.length <= keepPairs * 2) return messages;
    return messages.sublist(messages.length - keepPairs * 2);
  }

  /// 调用 LLM 生成摘要。
  Future<String> _summarize(List<AiMessage> oldMessages) async {
    final lines = oldMessages
        .where((m) => m.role != AiMessageRole.system)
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
