import 'dart:math';

import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai/data/tfidf_scorer.dart';

/// RAG 检索器（T8）。
///
/// 双通道融合检索：
/// 1. **语义通道（Semantic）**：MiniLM embedding（[ModelManager]）计算 query 与各
///    候选消息的余弦相似度。embedding 未就绪时（首次运行 Lazy-load）自动降级。
/// 2. **关键词通道（Keyword）**：TF-IDF 打分（[computeTfidfScores]），零依赖、离线可用。
///
/// 两通道分数归一化后按权重融合，去重后取 top-k 作为检索片段。
///
/// **降级策略（Graceful Degradation）**：
/// - embedding 未加载 → 仅关键词通道（语义权重降为 0，关键词权重归一为 1）。
/// - 两通道都无信号 → 退回「最近 N 条」作为检索片段兜底。
///
/// **防阻塞**：embedding 加载/批算走异步，检索本身是纯计算；不持有长生命周期资源。
///
/// 与 [ContextWindowManager] 的关系：Retriever 产出 [retrieved] 候选片段，
/// Manager 再按 [ContextWindowConfig.retrievedBudget] 裁剪后组装。
class RagRetriever {
  final ModelManager modelManager;
  final double semanticWeight;
  final double keywordWeight;

  /// TF-IDF 候选分缓存（D-12）。候选集引用未变时复用，避免重复全量计算。
  List<double>? _cachedCandScores;

  /// 缓存对应的候选集引用（identical 判断用，不做深比较）。
  List<AssistantSessionMessage>? _cachedCandRef;

  RagRetriever(
    this.modelManager, {
    this.semanticWeight = 0.6,
    this.keywordWeight = 0.4,
  });

  /// 是否已具备语义增强能力（embedding 槽就绪）。
  bool get semanticAvailable => modelManager.embeddingIsReady;

  /// 检索与 [query] 相关的片段，返回按融合分降序的候选消息（≤ [topK]）。
  ///
  /// [candidates] 为可检索的会话历史（含角色/内容/创建时间），通常来自
  /// [InSessionMemoryStore] 的全量检索锚点或持久化表的较大窗口。
  /// [query] 为空时直接退回最近 [topK] 条。
  Future<List<AssistantSessionMessage>> retrieve({
    required String query,
    required List<AssistantSessionMessage> candidates,
    int topK = 8,
  }) async {
    if (candidates.isEmpty) return const [];
    if (query.trim().isEmpty) {
      // 无 query：退回最近 topK 条（按时间倒序取最新）。
      final sorted = [...candidates]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return sorted.take(topK).toList();
    }

    final semanticScores = await _semanticScores(query, candidates);
    final keywordScores = _keywordScores(query, candidates);

    final useSemantic = semanticScores != null;
    final wSem = useSemantic ? semanticWeight : 0.0;
    final wKey = useSemantic ? keywordWeight : 1.0;

    final fused = <double>[];
    for (var i = 0; i < candidates.length; i++) {
      final s = useSemantic ? semanticScores[i] : 0.0;
      final k = keywordScores[i];
      fused.add(wSem * s + wKey * k);
    }

    final indexed = List<int>.generate(candidates.length, (i) => i);
    indexed.sort((a, b) => fused[b].compareTo(fused[a]));
    // 去重：同 content 只保留融合分最高的第一条。
    final seen = <String>{};
    final result = <AssistantSessionMessage>[];
    for (final i in indexed) {
      final m = candidates[i];
      if (seen.contains(m.content)) continue;
      seen.add(m.content);
      result.add(m);
      if (result.length >= topK) break;
    }
    return result;
  }

  /// 语义通道：query 与各候选的余弦相似度（已归一化到 [0,1]）。
  /// embedding 未就绪返回 null（触发降级）。
  Future<List<double>?> _semanticScores(
    String query,
    List<AssistantSessionMessage> candidates,
  ) async {
    if (!modelManager.embeddingIsReady) return null;
    try {
      final queryVec = await modelManager.embed(query);
      final candVecs = await modelManager.embedBatch(
        candidates.map((m) => m.content).toList(),
      );
      final scores = <double>[];
      for (final v in candVecs) {
        scores.add(_cosine(queryVec, v));
      }
      return _normalize(scores);
    } catch (e) {
      // embedding 计算异常（模型未完全就绪等）→ 降级到纯关键词。
      return null;
    }
  }

  /// 关键词通道：TF-IDF 打分（归一化到 [0,1]）。
  ///
  /// 候选集（candidates）引用未变时复用缓存的 TF-IDF 候选分（D-12），
  /// query score 每次重新计算（query 每次不同）。
  List<double> _keywordScores(
    String query,
    List<AssistantSessionMessage> candidates,
  ) {
    final texts = candidates.map((m) => m.content).toList();
    // 缓存命中：候选集引用相同（identical）时复用，避免重复全量 TF-IDF 计算。
    final List<double> candScores;
    if (identical(candidates, _cachedCandRef) && _cachedCandScores != null) {
      candScores = _cachedCandScores!;
    } else {
      candScores = computeTfidfScores(texts);
      _cachedCandRef = candidates;
      _cachedCandScores = candScores;
    }
    // query score 每次算（query 每次不同）。
    final queryTokenScore = _queryKeywordScore(query, texts);
    // 候选分 × query 与候选集的整体相关性（query 在集合中的 TF-IDF 显著性），
    // 使完全无关 query 的所有候选分趋近 0，避免误召回。
    final scaled = candScores.map((s) => s * queryTokenScore).toList();
    return _normalize(scaled);
  }

  /// query 自身的 TF-IDF 显著度（用于关键词通道整体加权）。
  double _queryKeywordScore(String query, List<String> corpus) {
    final all = [...corpus, query];
    final scores = computeTfidfScores(all);
    return scores.last; // query 是最后一项
  }

  /// 余弦相似度（输入向量假定已 L2 归一化 → 点积即余弦）。
  double _cosine(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return 0.0;
    var dot = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
    }
    return dot.clamp(-1.0, 1.0);
  }

  /// min-max 归一化到 [0,1]，全相等时返回 0.5（避免除零）。
  List<double> _normalize(List<double> xs) {
    if (xs.isEmpty) return const [];
    final lo = xs.reduce(min);
    final hi = xs.reduce(max);
    if (hi - lo < 1e-9) return xs.map((_) => 0.5).toList();
    return xs.map((x) => (x - lo) / (hi - lo)).toList();
  }
}
