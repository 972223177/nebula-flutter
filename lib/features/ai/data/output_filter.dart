import 'package:aho_corasick/aho_corasick.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// 输出过滤器（SVC-03）。
///
/// AC 自动机敏感词过滤 + Unicode NFKC 归一化 + 输出格式解析 + 长度限制
/// + AI 标识注入。是 SmartReplyService（09-06）输出后处理的依赖。
///
/// ## 词库来源（架构变更）
///
/// 敏感词**不再硬编码于 assets**，改为**服务端动态拉取**
/// （`system/sensitive-word/download`，分页聚合），并由 `SensitiveWordNotifier`
/// 在收到 `SENSITIVE_WORD_UPDATED` 推送时热更新。本类只持有当前词库快照，
/// 通过 [setWords] 重建 AC 自动机，**不负责任何网络请求**。未加载任何词时
/// 退化为「不过滤」（NFKC 归一化仍执行），保证过滤服务始终可用。
///
/// 注意（预期行为）：敏感词匹配依赖 NFKC 归一化才能跨全角/半角、连字等变体命中，
/// 因此返回文本会以 NFKC 形式输出（可能改变原文字形，如全角→半角、`①`→`1`、连字
/// 展开），其长度也可能变化。这是"为就地打码而统一归一化"的设计权衡，属预期行为；
/// 调用方不应假定返回串与输入串逐字符一致。
class OutputFilter {
  /// 构造即基于 [initialWords] 构建 AC 自动机（默认空 → 不过滤）。
  OutputFilter({List<String> initialWords = const []}) {
    setWords(initialWords);
  }

  /// 当前 AC 自动机（始终非空，空词库时为「不过滤」自动机）。
  AhoCorasick _ac = AhoCorasick.fromWordList(const []);

  /// 用最新词库（通常来自服务端）重建 AC 自动机。
  ///
  /// 空列表/仅空白词 → 退化为「不过滤」自动机。构造与热更新共用同一入口，
  /// 保证首次加载与推送刷新走完全一致路径；重建为同步操作（单线程，无竞态）。
  void setWords(List<String> words) {
    final cleaned = words
        .where((w) => w.trim().isNotEmpty)
        .map((w) => w.trim())
        .toList(growable: false);
    _ac = AhoCorasick.fromWordList(cleaned);
  }

  /// Unicode NFKC 归一化 + 移除零宽/控制字符。
  String _normalizeNfkc(String text) {
    final normalized = unorm.nfkc(text);
    return normalized.replaceAll(
      RegExp(r'[\u200B-\u200D\uFEFF\u00AD]'),
      '',
    );
  }

  /// 过滤敏感词：先 NFKC 归一化，再 AC 匹配命中词并打码为 `*`。
  ///
  /// 返回值为 NFKC 归一化后的文本（见类文档「预期行为」说明）。当前词库为空时
  /// 直接返回归一化串（不过滤）；有命中时命中位置以 `*` 替换。
  Future<String> filter(String text) async {
    final normalized = _normalizeNfkc(text);
    final matches = _ac.matches(normalized);
    if (matches.isEmpty) return normalized;
    final chars = normalized.split('');
    for (final m in matches) {
      final end = m.startIndex + m.word.length;
      final clampedEnd = end < chars.length ? end : chars.length;
      for (var i = m.startIndex; i < clampedEnd; i++) {
        chars[i] = '*';
      }
    }
    return chars.join();
  }

  /// 将原始输出按分隔符切分为 2-3 条候选，去空/trim/去编号前缀/丢解释性文字。
  List<String> parseCandidates(String raw) {
    final lines = raw
        .split(RegExp(r'\n\s*\n|---+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .where((s) => !s.contains('注：') && !s.contains('说明'))
        .map((s) => s.replaceFirst(RegExp(r'^\s*\d+[.、)]\s*'), ''))
        .toList(growable: false);
    return lines;
  }

  /// 超长截断并追加 `…`（保留 [maxChars] 内）。
  String enforceLength(String text, {int maxChars = 200}) {
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars)}…';
  }

  /// 在文本末尾追加 AIGC 合规标识（仅最终对外输出时调用）。
  String injectAiTag(String text) => '$text\n\n[AI] 由 AI 生成，仅供参考';

  /// 组合处理：filter 后的首条候选经长度限制返回（AI 标识由调用方注入）。
  Future<String> process(String raw) async {
    final filtered = await filter(raw);
    final candidates = parseCandidates(filtered);
    if (candidates.isEmpty) return '';
    return enforceLength(candidates.first);
  }
}
