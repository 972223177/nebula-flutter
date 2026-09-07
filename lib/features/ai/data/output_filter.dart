import 'dart:isolate';

import 'package:aho_corasick/aho_corasick.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/utils/generation_guard.dart';

/// 输出过滤器（SVC-03）。
///
/// AC 自动机敏感词过滤 + Unicode NFKC 归一化 + 输出格式解析 + 长度限制
/// + AI 标识注入。是 SmartReplyService（09-06）输出后处理的依赖。
///
/// ## 词库来源（架构变更）
///
/// 敏感词**不再硬编码于 assets**，改为**服务端动态拉取**
/// （`system/sensitive_word_download`，分页聚合），并由 `SensitiveWordNotifier`
/// 在收到 `SENSITIVE_WORD_UPDATED` 推送时热更新。本类只持有当前词库快照，
/// 通过 [setWords] 重建 AC 自动机，**不负责任何网络请求**。未加载任何词时
/// 退化为「不过滤」（NFKC 归一化仍执行），保证过滤服务始终可用。
///
/// 注意（预期行为）：敏感词匹配依赖 NFKC 归一化才能跨全角/半角、连字等变体命中，
/// 因此返回文本会以 NFKC 形式输出（可能改变原文字形，如全角→半角、`①`→`1`、连字
/// 展开），其长度也可能变化。这是"为就地打码而统一归一化"的设计权衡，属预期行为；
/// 调用方不应假定返回串与输入串逐字符一致。
class OutputFilter {
  static final _log = const AiSmartReplyLog('OutputFilter');

  /// 构造即基于 [initialWords] 构建 AC 自动机（默认空 → 不过滤）。
  OutputFilter({List<String> initialWords = const []}) {
    setWords(initialWords);
  }

  /// 当前 AC 自动机（始终非空，空词库时为「不过滤」自动机）。
  AhoCorasick _ac = AhoCorasick.fromWordList(const []);

  /// 后台构建竞态守卫（setWordsInBackground）：仅最新一次发起的构建允许写入
  /// [_ac]，过期结果（先发后到）丢弃。机制为通用工具 [GenerationGuard]。
  final GenerationGuard _guard = GenerationGuard();

  /// 用最新词库（通常来自服务端）重建 AC 自动机。
  ///
  /// 空列表/仅空白词 → 退化为「不过滤」自动机。构造与热更新共用同一入口，
  /// 保证首次加载与推送刷新走完全一致路径；重建为同步操作（单线程，无竞态）。
  ///
  /// **适用小词表**（构造器默认空词库、登出清空、测试注入）：同步构建无
  /// isolate 开销。服务端全量词库（可达数千条）请用 [setWordsInBackground]。
  void setWords(List<String> words) {
    final cleaned = _clean(words);
    _ac = AhoCorasick.fromWordList(cleaned);
  }

  /// 用服务端全量词库在**后台 isolate** 重建 AC 自动机（启动链路 P0-2′）。
  ///
  /// 词库可达数千条，`AhoCorasick.fromWordList` 同步构建会阻塞主 isolate
  /// 数十毫秒且恰好与会话列表首帧入场动画窗口重叠。改经 [Isolate.run] 在
  /// 后台构建（[AhoCorasick] 为纯数据结构，可安全跨 isolate 传递）。
  ///
  /// 竞态守卫：初始拉取与 `SENSITIVE_WORD_UPDATED` 热更新可能并发发起，
  /// 以单调代数保证仅最新一次构建的结果生效，先发后到的过期结果丢弃
  /// （同步版"单线程无竞态"的等价保证）。
  Future<void> setWordsInBackground(List<String> words) async {
    final gen = _guard.next();
    final cleaned = _clean(words);
    if (cleaned.isEmpty) {
      // 空词库（登出清空等）：同步退化，不为空转开 isolate。
      if (!_guard.isStale(gen)) {
        _ac = AhoCorasick.fromWordList(const []);
      }
      return;
    }
    final ac = await Isolate.run(() => AhoCorasick.fromWordList(cleaned));
    if (!_guard.isStale(gen)) {
      _ac = ac;
    }
  }

  /// 词表清洗：去空白项 / trim（setWords 与 setWordsInBackground 共用）。
  static List<String> _clean(List<String> words) => words
      .where((w) => w.trim().isNotEmpty)
      .map((w) => w.trim())
      .toList(growable: false);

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

  /// 剥离模型思考链 `<think>...</think>`（Qwen3 / MiniCPM5 等默认会吐）。
  ///
  /// 防御性兜底：引擎层（[LlmEngineChannel]）已默认关闭 thinking，但仍有极少量
  /// 残留可能；此处清掉所有思考块，避免其被 [parseCandidates] 当候选显示
  /// （现象：「生成失败」或「一串字符串」）。
  ///
  /// 支持多块、跨换行、大小写无关；截断导致的未闭合 `<think:6124c78e>`/`</think:6124c78e>` 标签也一并移除。
  String _stripThink(String text) {
    var s = text.replaceAllMapped(
      RegExp(r'<think>[\s\S]*?<\/think>', caseSensitive: false),
      (_) => '',
    );
    s = s
        .replaceAll(RegExp(r'</?think>', caseSensitive: false), '')
        .replaceAll(RegExp(r'</think\s*>', caseSensitive: false), '');
    return s;
  }

  /// 将原始输出按分隔符切分为 2-3 条候选，去空/trim/去编号前缀/丢解释性文字。
  List<String> parseCandidates(String raw) {
    final cleaned = _stripThink(raw);
    final lines = cleaned
        .split(RegExp(r'\n\s*\n|---+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .where((s) => !s.contains('注：') && !s.contains('说明'))
        .map((s) => s.replaceFirst(RegExp(r'^\s*\d+[.、)]\s*'), ''))
        .toList(growable: false);
    _log.debug('解析候选: 原始长度=${raw.length} 候选数=${lines.length}');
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
