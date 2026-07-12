import 'dart:async';
import 'dart:math';

import '../../../core/services/llm/model_manager.dart';
import '../../../core/utils/ai_smart_reply_log.dart';
import '../../../core/services/local/daos/messages_dao.dart';
import '../../../features/chat/data/models/message_model.dart';
import '../../../features/model_management/data/models/model_info.dart';
import 'content_extractor.dart';

/// 动态上下文选择器（SVC-01）。
///
/// 从 Drift [MessagesDao] 读取会话消息，综合 TF-IDF 关键词丰富度、时间衰减加权、
/// 与 Embedding 语义相似度（[ModelManager.embeddingIsReady] 门控，未加载时
/// fallback 纯 TF-IDF）融合打分，筛选 top-N 上下文供 Prompt 构建。
class DynamicContextSelector {
  /// 半衰期 7 天（[待决议-E] 落定）。
  static const Duration _halfLife = Duration(days: 7);

  /// TF-IDF 权重（[待决议-E] 落定）。
  static const double _alpha = 0.4;

  /// 时间衰减权重（[待决议-E] 落定）。
  static const double _beta = 0.3;

  /// Embedding 余弦权重（[待决议-E] 落定）。
  static const double _gamma = 0.3;

  /// 私聊/群聊各取上下文条数上限（[待决议-E] 落定）。
  static const int _maxContext = 20;

  /// 进入选择器前一次性读取的最近消息条数上限（P-2）。
  ///
  /// 超大会话若全表载入会阻塞主 isolate + 逐条 embed；限定到最近 200 条
  /// 足以覆盖 top-20 上下文选择，且代价可控（[待决议-E] 落定取值）。
  static const int kRecentReadLimit = 200;

  final ModelManager _manager;
  final MessagesDao _dao;
  final ContentExtractor _extractor;

  /// 构造注入模型管理器、消息 DAO 与内容抽取器。
  DynamicContextSelector(this._manager, this._dao, this._extractor);

  static final _log = const AiSmartReplyLog('DynamicContextSelector');

  /// embedding 模型惰性加载守卫：保证并发首次触发 [ModelManager.load]
  /// （slot=embedding）时串行化，不重复加载；加载完成（成功/失败）后置位，
  /// 后续调用直接复用结果，不再重复触发 [ModelManager.load]。
  Completer<void>? _embedLoadCompleter;

  /// 语义增强是否可用（embedding 槽已加载）。供 UI 展示降级提示（D-03）。
  bool get semanticEnhancementAvailable => _manager.embeddingIsReady;

  /// 惰性确保 embedding 模型已加载（首次语义检索时触发，[待决议-E] 落地）。
  ///
  /// M-2 修复：去掉「失败即永久不再尝试」的硬门控。每次调用时若未就绪则尝试
  /// [ModelManager.load]（受 ModelManager 引用计数 + RAM 门控保护，失败应静默降级）；
  /// 加载失败不向上抛、不写死永久位，本次调用降级纯 TF-IDF，下次 [selectContext]
  /// 仍会重试，避免瞬时 OOM 永久丢失语义增强能力。并发首发改用同一 [Completer]
  /// 等待，避免重复触发。
  Future<void> _ensureEmbeddingLoaded() async {
    if (_manager.embeddingIsReady) return;
    if (_embedLoadCompleter != null) {
      await _embedLoadCompleter!.future;
      return;
    }
    final completer = Completer<void>();
    _embedLoadCompleter = completer;
    try {
      final model = modelInfoById('minilm_embed');
      await _manager.load(model, slot: ModelSlot.embedding);
      _log.info('embedding 模型已惰性加载，启用语义增强');
    } catch (e) {
      _log.warning('embedding 模型加载失败，本次降级纯 TF-IDF: $e');
    } finally {
      _embedLoadCompleter = null;
      completer.complete();
    }
  }

  /// 选择上下文消息。
  ///
  /// [conversationId]/[userId] 定位会话；[isGroup] 控制群聊 @self 提及加权；
  /// [selfMentionPattern] 群聊 @提及判定正则文本；[currentInput] 为当前用户输入，
  /// 非空时作为语义查询锚点（否则回退到最新非空消息内容）。
  ///
  /// P-2 修复：进入选择器前仅读取最近 [kRecentReadLimit] 条消息（sortKey DESC，
  /// 最新在前），避免超大会话全表载入 + 逐条 embed 阻塞主 isolate。
  ///
  /// 错误传播铁律：[MessagesDao] 异常直接抛出，不捕获。
  Future<List<MessageModel>> selectContext({
    required String conversationId,
    required String userId,
    required bool isGroup,
    String? selfMentionPattern,
    String? currentInput,
  }) async {
    // P-2：仅读最近 N 条候选，再进选择器（避免全表载入）。
    final msgs = await _dao.listRecentByConversation(
      conversationId,
      limit: kRecentReadLimit,
    );
    if (msgs.isEmpty) return const [];

    final tfidfScores = _tfidfScores(msgs);
    // H-3 修复：watchByConversation/listRecentByConversation 返回 sortKey DESC，
    // msgs[0] 为最新、msgs.last 为最旧。锚点须取「最新非空消息」，而非最旧。
    final query = (currentInput != null && currentInput.trim().isNotEmpty)
        ? currentInput
        : msgs
            .firstWhere(
              (m) => m.content.trim().isNotEmpty,
              orElse: () => msgs.first,
            )
            .content;

    // 首次需要语义向量时惰性加载 embedding 模型（内置 minilm_embed，免下载）。
    // 失败时降级纯 TF-IDF，不影响上下文选择主链路。
    if (!_manager.embeddingIsReady) {
      await _ensureEmbeddingLoaded();
    }

    // query 向量在循环外仅计算一次（避免对每条消息重复 embed 同一 query，
    // 同时绕过 ModelManager.embed 的串行锁放大延迟）。
    final qVec = _manager.embeddingIsReady ? await _manager.embed(query) : null;
    if (qVec != null) {
      _log.info(
        '语义增强参与推理: query=${query.length}字符, 向量维度=${qVec.length}, '
        '候选消息=${msgs.length}条',
      );
    } else {
      _log.info('语义增强未参与（Embedding 未就绪），降级纯 TF-IDF');
    }

    final semanticScores = <double>[];
    final scored = <_ScoredMsg>[];
    for (var i = 0; i < msgs.length; i++) {
      final decay = _decay(msgs[i].sortKey);
      final semantic = await _semanticScore(qVec, msgs[i].content);
      semanticScores.add(semantic);
      var score = _alpha * tfidfScores[i] + _beta * decay + _gamma * semantic;
      if (isGroup &&
          selfMentionPattern != null &&
          msgs[i].content.contains(selfMentionPattern)) {
        score *= 1.5;
      }
      scored.add(_ScoredMsg(msgs[i], score));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    if (qVec != null) {
      final used = semanticScores.where((s) => s > 0).length;
      final maxSemantic =
          semanticScores.fold(0.0, (double a, double b) => a > b ? a : b);
      _log.info(
        '语义增强推理汇总: 有效语义分=$used/${msgs.length}条, '
        '最大语义分=${maxSemantic.toStringAsFixed(3)}',
      );
    }
    return scored.take(_maxContext).map((s) => s.msg).toList(growable: false);
  }

  /// 分词：英文/数字按词切分小写；中文相邻字符 bigram。
  List<String> _tokenize(String text) {
    final tokens = <String>[];
    for (final m in RegExp(r'\w+').allMatches(text.toLowerCase())) {
      tokens.add(m.group(0)!);
    }
    final han = text.runes
        .where((r) => r >= 0x4E00 && r <= 0x9FFF)
        .toList(growable: false);
    for (var i = 0; i + 1 < han.length; i++) {
      tokens.add(String.fromCharCodes([han[i], han[i + 1]]));
    }
    return tokens;
  }

  /// 计算每条消息的 TF-IDF 代表分（词频 × IDF 求和）。
  List<double> _tfidfScores(List<MessageModel> msgs) {
    final n = msgs.length;
    final tokenLists =
        msgs.map((m) => _tokenize(_extractor.extractText(m))).toList();
    final df = <String, int>{};
    for (final tokens in tokenLists) {
      final uniq = <String>{}..addAll(tokens);
      for (final t in uniq) {
        df[t] = (df[t] ?? 0) + 1;
      }
    }
    final scores = <double>[];
    for (final tokens in tokenLists) {
      if (tokens.isEmpty) {
        scores.add(0);
        continue;
      }
      final tf = <String, double>{};
      for (final t in tokens) {
        tf[t] = (tf[t] ?? 0) + 1;
      }
      var s = 0.0;
      tf.forEach((t, c) {
        final idf = log((n + 1) / (1 + (df[t] ?? 0)));
        s += (c / tokens.length) * idf;
      });
      scores.add(s);
    }
    return scores;
  }

  /// 时间衰减：指数衰减，半衰期 7 天。
  double _decay(int sortKey) {
    final nowSec = DateTime.now().millisecondsSinceEpoch / 1000;
    final deltaDays = (nowSec - sortKey / 1000) / 86400;
    final lambda = log(2) / _halfLife.inDays;
    return exp(-lambda * deltaDays);
  }

  /// 语义相似度：embedding 槽就绪时返回 query 与文本向量余弦，否则 0。
  ///
  /// [qVec] 为调用方在循环外预计算的 query 向量；为 null 时直接返回 0
  /// （embedding 槽未就绪，fallback 纯 TF-IDF）。
  Future<double> _semanticScore(List<double>? qVec, String text) async {
    if (qVec == null) return 0;
    final t = await _manager.embed(text);
    return _cosine(qVec, t);
  }

  double _cosine(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final len = a.length < b.length ? a.length : b.length;
    var dot = 0.0;
    var na = 0.0;
    var nb = 0.0;
    for (var i = 0; i < len; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na == 0 || nb == 0) return 0;
    return dot / (sqrt(na) * sqrt(nb));
  }
}

class _ScoredMsg {
  final MessageModel msg;
  final double score;
  _ScoredMsg(this.msg, this.score);
}
