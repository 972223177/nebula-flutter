/// ToolSelector：按用户意图选择外部服务工具（Phase 10，FC-01/FC-02）。
///
/// 服务多时，把所有工具定义注入 LLM 会撑爆 context（AI-SPEC §4b Context Window
/// Management）。初版用 [KeywordToolSelector]：按用户意图与服务 name/description
/// 做**大小写不敏感**关键字匹配，按匹配强度排序取 top-K（默认 5）。
///
/// 纯函数、可单测。无匹配返回空列表（ReAct 上层据此判断无工具可用，不抛）。
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';

/// 工具选择器抽象。
abstract class ToolSelector {
  /// 从 [services] 中选出与 [userIntent] 最匹配的 top-[topK] 个服务。
  List<NebulaService> select(
    List<NebulaService> services,
    String userIntent, {
    int topK = 5,
  });
}

/// 关键字匹配工具选择器。
///
/// 兼容中文（无空格分词）与英文：把用户意图与服务的 name/description 转为
/// **字符 bigram（相邻 2 字符）集合**，按「意图与服务文本的公共 bigram 加权和」
/// 计分排序取 top-K。中文整句无需分词即可可靠匹配（如「帮我查天气」与
/// 「天气查询」共享 bigram『天气』）。
class KeywordToolSelector implements ToolSelector {
  /// 服务名命中权重（name 的 bigram 比 description 的更可信）。
  static const double _nameWeight = 2.0;
  static const double _descWeight = 1.0;

  const KeywordToolSelector();

  @override
  List<NebulaService> select(
    List<NebulaService> services,
    String userIntent, {
    int topK = 5,
  }) {
    if (userIntent.trim().isEmpty || services.isEmpty) return const [];
    final intentBigrams = _bigrams(userIntent);

    final scored = <_Scored>[];
    for (final s in services) {
      final score = _scoreService(s, intentBigrams);
      if (score > 0) scored.add(_Scored(s, score));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(topK).map((e) => e.service).toList();
  }

  /// 生成字符 bigram 集合（小写；中文按 2 字、英文按相邻 2 字母）。
  static Set<String> _bigrams(String text) {
    final normalized = text.toLowerCase();
    final out = <String>{};
    for (var i = 0; i + 1 < normalized.length; i++) {
      out.add(normalized.substring(i, i + 2));
    }
    return out;
  }

  /// 计算单个服务对意图 bigram 的匹配得分。
  static double _scoreService(NebulaService service, Set<String> intentBigrams) {
    final name = _bigrams(service.name);
    final desc = _bigrams(service.description);
    var score = 0.0;
    for (final b in intentBigrams) {
      if (name.contains(b)) score += _nameWeight;
      if (desc.contains(b)) score += _descWeight;
    }
    return score;
  }
}

class _Scored {
  final NebulaService service;
  final double score;

  const _Scored(this.service, this.score);
}
