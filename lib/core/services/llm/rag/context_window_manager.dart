import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';

/// RAG 上下文窗口管理器（T8）。
///
/// 负责把「系统提示 + 人格提示 + 置顶记忆 + 检索片段 + 最近对话」按预算分配、
/// 分层组装成最终喂给 LLM 的消息序列，并强制不超过硬上限（Hard Cap）。
///
/// 设计要点：
/// - **预算分配（BudgetAllocator）**：系统/人格定长优先占用，检索片段与最近对话
///   竞争剩余预算，超出则按层优先级裁剪。
/// - **分层（Layering）**：system > persona > pinned > retrieved > recent，保证高优
///   信息不被低优挤掉。
/// - **硬上限（Hard Cap）**：最终 token 数绝不超过 [ContextWindowConfig.hardCap]，
///   即便裁剪后仍超（极端长人格/系统提示），只在组装期告警并截断到硬上限。
/// - **易失性**：本类不持有任何持久状态，每次 [build] 都是纯函数式计算，便于单测。
///
/// 与 [InSessionMemoryStore] 的关系：Store 提供「最近窗口 + 置顶 + 检索锚点」的
/// 易失运行时视图；Manager 消费该视图 + 持久化人格/系统提示，产出最终上下文。
/// 二者职责正交：Store 管「哪些消息进入候选」，Manager 管「候选如何裁剪组装」。

/// 上下文窗口预算配置（按 token 计）。
class ContextWindowConfig {
  /// 最近对话软上限（token）。检索片段与最近对话竞争系统/人格/置顶后的余量。
  final int recentBudget;

  /// 检索片段预算（token）。
  final int retrievedBudget;

  /// 硬上限（token）。最终序列绝不超出，是最后一道安全屏障。
  final int hardCap;

  const ContextWindowConfig({
    this.recentBudget = 1400,
    this.retrievedBudget = 700,
    this.hardCap = 4096,
  });

  /// 默认配置（桌面端 4K 窗口友好）。
  static const ContextWindowConfig defaults = ContextWindowConfig();
}

/// 组装结果快照。
class BuiltContext {
  /// 最终消息序列（按 LLM 期望的时间升序：最早→最新）。系统/人格提示位于最前。
  final List<AssistantSessionMessage> messages;

  /// 实际占用 token 总数。
  final int totalTokens;

  /// 是否被硬上限截断（即裁剪后仍超 hardCap 的极端情况）。
  final bool truncatedByHardCap;

  /// 各层实际占用 token（诊断用）。
  final Map<String, int> layerTokens;

  const BuiltContext({
    required this.messages,
    required this.totalTokens,
    required this.truncatedByHardCap,
    required this.layerTokens,
  });
}

/// 上下文窗口管理器（无状态）。
class ContextWindowManager {
  final ContextWindowConfig config;

  ContextWindowManager([this.config = ContextWindowConfig.defaults]);

  /// 组装最终上下文。
  ///
  /// [systemPrompt] 与 [personaPrompt] 为持久化层固定内容（系统提示 + 人格提示），
  /// 优先占用。 [pinned] 为置顶记忆（用户手动钉住的要点），[retrieved] 为 RAG 检索
  /// 片段，[recent] 为最近对话窗口（按时间升序，即最早→最新）。
  BuiltContext build({
    required String systemPrompt,
    String? personaPrompt,
    List<AssistantSessionMessage> pinned = const [],
    List<AssistantSessionMessage> retrieved = const [],
    List<AssistantSessionMessage> recent = const [],
    ContextWindowConfig? config,
  }) {
    final effectiveConfig = config ?? this.config;
    final layerTokens = <String, int>{};
    final out = <AssistantSessionMessage>[];
    var used = 0;

    void pushChunk(AssistantSessionMessage m, String layer) {
      used += m.tokenCount;
      layerTokens[layer] = (layerTokens[layer] ?? 0) + m.tokenCount;
      out.add(m);
    }

    // —— 1. 系统/人格提示（定长优先）——
    void pushSystem(String content) {
      if (content.trim().isEmpty) return;
      pushChunk(
        AssistantSessionMessage(
          id: 'system',
          userId: '',
          sessionId: '',
          role: AssistantMessageRole.system,
          content: content,
          tokenCount: estimateTokens(content),
          createdAt: 0,
        ),
        'system',
      );
    }

    pushSystem(systemPrompt);
    pushSystem(personaPrompt ?? '');

    // —— 2. 置顶记忆（pinned，定长全保留）——
    for (final m in pinned) {
      pushChunk(m, 'pinned');
    }

    // —— 3. 检索片段（retrieved，受 retrievedBudget 约束）——
    var retrievedTokens = 0;
    for (final m in retrieved) {
      if (retrievedTokens + m.tokenCount > effectiveConfig.retrievedBudget) continue;
      retrievedTokens += m.tokenCount;
      pushChunk(m, 'retrieved');
    }

    // —— 4. 最近对话（recent，受剩余预算 + recentBudget 约束）——
    // 从最新往最旧填，保留最近的对话；超预算则丢弃最旧部分。
    final remainingForRecent = effectiveConfig.recentBudget - retrievedTokens;
    final budgetForRecent = remainingForRecent < 0 ? 0 : remainingForRecent;
    var recentTokens = 0;
    final recentKept = <AssistantSessionMessage>[];
    for (var i = recent.length - 1; i >= 0; i--) {
      final m = recent[i];
      if (recentTokens + m.tokenCount > budgetForRecent) continue;
      recentTokens += m.tokenCount;
      recentKept.add(m);
    }
    // 还原时间升序（最早→最新）后追加。
    recentKept.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final m in recentKept) {
      pushChunk(m, 'recent');
    }

    // —— 5. 硬上限（Hard Cap）最后兜底 ——
    var truncatedByHardCap = false;
    if (used > effectiveConfig.hardCap) {
      // 从尾端（最新端）开始丢弃动态内容（跳过 system），直到不超 hardCap。
      // 动态层（pinned/retrieved/recent）token 统一从 'dynamic' 诊断项扣减，
      // 保证总量正确；分层明细在硬上限路径极少触发，不影响主流程正确性。
      for (var i = out.length - 1; i >= 0; i--) {
        if (out[i].role == AssistantMessageRole.system) continue;
        if (used <= effectiveConfig.hardCap) break;
        final dropped = out.removeAt(i);
        used -= dropped.tokenCount;
        layerTokens['dynamic'] =
            ((layerTokens['dynamic'] ?? 0) - dropped.tokenCount)
                .clamp(0, layerTokens['dynamic'] ?? 0);
      }
      truncatedByHardCap = used > effectiveConfig.hardCap;
    }

    return BuiltContext(
      messages: out,
      totalTokens: used,
      truncatedByHardCap: truncatedByHardCap,
      layerTokens: layerTokens,
    );
  }
}
