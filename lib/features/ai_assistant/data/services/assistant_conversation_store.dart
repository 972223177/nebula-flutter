import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';

/// 会话对话存储（从 AssistantService 拆出，架构优化）。
///
/// 职责：
/// 1. **消息落盘**：经 [memoryStore] 单源写入用户/助手消息（SSOT 由
///    [InSessionMemoryStore] 内部绑定 [AssistantSessionRepo] 保证）。
/// 2. **意图状态槽（架构级延续核心）**：维护 [_lastTopic]，用户说「继续/接着/
///    然后呢」等延续词时复用上一话题，把跨轮意图推断从模型转移到代码显式指令，
///    不依赖 recent 是否被 token 裁剪。
///
/// 依赖仅 [InSessionMemoryStore]（构造注入），无 ReAct/上下文依赖——纯对话
/// 存储逻辑，可独立单测。
class AssistantConversationStore {
  /// 易失会话记忆（最近窗口，内部绑定 sessionRepo 单源落盘）。
  final InSessionMemoryStore memoryStore;

  AssistantConversationStore({required this.memoryStore});

  /// 延续意图正则：用户说这些词时意图是"延续上一话题"，而非新问题。
  ///
  /// 只匹配独立短词（避免误伤正常长句里的"继续"），并覆盖高频口语变体
  /// （"继续啊/接着呢/往下讲/再来说说"等）。命中后走意图状态机注入
  /// [_lastTopic] 状态槽，不依赖 recent 是否被 token 裁剪（架构级缓解，见下）。
  static final RegExp _continuationPattern = RegExp(
    r'^(下一个|再来一个|换一个|换条|别的|下一条|再一个|再讲|再来|继续|接着|'
    r'还有吗|还有没|就这些吗|那再来说说|下个笑话|再来点|继续啊|继续呢|'
    r'接着呢|往下讲|再来说说|还有呢|然后呢|然后|别的呢|其他的呢|多来点|'
    r'再多点|再来|多讲几个|继续继续)$',
  );

  /// 会话内最近一次非延续 user 意图（状态槽，架构级延续的核心）。
  ///
  /// 由调用方在记录每条 user 消息时经 [trackTopic] 写入：非延续 query 更新该槽，
  /// 延续 query 复用该槽（不清空），从而把「上一话题」从「recent 是否被 token 裁剪」
  /// 中解耦出来——即便上下文预算把旧对话裁掉，状态槽仍保留最近意图，任意延续表达
  /// 都能复用，无需枚举词表堵漏。
  String _lastTopic = '';

  /// 记录一条 user 意图到状态槽（供延续意图复用）。
  ///
  /// [query] 为延续意图时不更新槽（保持上一话题）；否则更新为当前 query。
  /// 应在用户消息落盘/入窗口时调用，保证槽始终指向「最近一次实质性问题」。
  void trackTopic(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    if (_continuationPattern.hasMatch(trimmed)) return; // 延续意图，保留上一话题
    _lastTopic = trimmed;
  }

  /// 当前会话最近一次实质 user 意图（状态槽，测试 / 可观测用）。
  String get lastTopic => _lastTopic;

  /// 判断 [query] 是否为延续意图（独立短词命中延续词表）。
  bool isContinuation(String query) =>
      _continuationPattern.hasMatch(query.trim());

  /// 归一化延续指令（架构级缓解 0.5B 小模型"下一个"不延续，替代堵 prompt 漏洞）。
  ///
  /// 用户 query 是延续意图时，从状态槽 [_lastTopic] 提取上一轮 user 意图，
  /// 明确告诉模型"延续上一话题，不要反问"，把跨轮意图推断从模型转移到代码。
  /// [history] 保留仅作兜底（状态槽为空时从 history 倒数第二条 user 推导）；
  /// 若两者都无上一话题则原样返回 query，不强制延续。
  ///
  /// 相比纯词表方案：状态槽由 [trackTopic] 在每次实质 user 消息时维护，不依赖
  /// recent 是否被 token 裁剪，因此"继续/接着/然后呢"等任意延续表达都能复用
  /// 最近话题，无需反复发版补词。
  String normalizeContinuation(
    String query,
    List<AssistantSessionMessage> history,
  ) {
    final trimmed = query.trim();
    if (trimmed.isEmpty || !_continuationPattern.hasMatch(trimmed)) {
      return query; // 非延续意图，原样
    }
    // 优先用状态槽；为空时兜底从 history 倒数第二条 user 推导。
    var topic = _lastTopic.trim();
    if (topic.isEmpty) {
      final userMsgs =
          history.where((m) => m.role == AssistantMessageRole.user).toList();
      if (userMsgs.length >= 2) {
        topic = userMsgs[userMsgs.length - 2].content.trim();
      }
    }
    if (topic.isEmpty) return query; // 首轮无上一话题
    return '继续上一话题。你上一轮用户说的是："$topic"，请延续这个话题'
        '（如话题是冷笑话就再讲一个，是故事就继续往下讲），直接回答，'
        '不要反问用户要什么、不要重新开始自我介绍。';
  }

  /// 写入用户消息并刷新易失记忆。
  ///
  /// 落盘由 [memoryStore.append] 内部经 [InSessionMemoryStore] 绑定的
  /// [AssistantSessionRepo] 单源完成（禁止双源漂移）。
  Future<AssistantSessionMessage> recordUserMessage({
    required AssistantSessionMessage message,
  }) async {
    await memoryStore.append(message);
    return message;
  }

  /// 写入助手消息并刷新易失记忆（[toolEnriched] 为工具回填后的最终内容）。
  ///
  /// 落盘由 [memoryStore.append] 内部经 [InSessionMemoryStore] 绑定的
  /// [AssistantSessionRepo] 单源完成。
  Future<AssistantSessionMessage> recordAssistantMessage({
    required AssistantSessionMessage message,
    String? toolEnriched,
  }) async {
    final finalMsg = toolEnriched != null && toolEnriched != message.content
        ? AssistantSessionMessage(
            id: message.id,
            userId: message.userId,
            sessionId: message.sessionId,
            role: message.role,
            content: toolEnriched,
            tokenCount: estimateTokens(toolEnriched),
            createdAt: message.createdAt,
          )
        : message;
    await memoryStore.append(finalMsg);
    return finalMsg;
  }
}
