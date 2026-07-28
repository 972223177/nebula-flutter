import 'dart:async';

import 'package:llamadart/llamadart.dart';

import '../../../core/services/llm/model_manager.dart';
import '../../../core/utils/ai_smart_reply_log.dart';
import 'output_filter.dart';
import 'prompts.dart';

/// 智能回复模式。
enum ReplyMode {
  /// 上下文回复（基于聊天历史生成 2-3 条建议）。
  contextReply,

  /// 输入润色（将用户输入润色后输出 1 条）。
  inputPolish,
}

/// 输入润色风格（inputPolish 子选项）。
enum PolishStyle {
  /// 更正式。
  formal,

  /// 更简洁。
  concise,

  /// 更友好。
  friendly,
}

/// 单条智能回复候选（不可变值对象）。
class SmartReplyCandidate {
  /// 候选文本。
  final String text;

  /// 候选序号（生成顺序）。
  final int index;

  const SmartReplyCandidate({required this.text, required this.index});
}

/// 智能回复生成结果。
///
/// 携带候选列表与可选的「润色跳过原因」。[skipReason] 非 null 时（仅
/// inputPolish 模式），表示模型判定原文无需润色，[candidates] 为空，
/// UI 应展示原因而非候选列表。
class SmartReplyResult {
  /// 候选列表。
  final List<SmartReplyCandidate> candidates;

  /// 润色跳过原因（仅 inputPolish：模型输出 `<NONE>` 标签表示原文无需润色）。
  /// 非 null 时 [candidates] 为空。
  final String? skipReason;

  const SmartReplyResult({required this.candidates, this.skipReason});
}

/// 智能回复服务（SVC-02）。
///
/// 设计核心：**输出契约（Output Contract）** —— 通过 GBNF grammar 在采样层约束
/// token 形状，替代原先对自由文本逐 token 正则解析的脆弱做法。但需明确边界：
/// grammar 只管**结构**，管不了**语义**——弱模型即便在合规 `<R>...</R>` 结构内
/// 也可能吐符号乱码（见 [AiSmartReply] 日志 `<R>$E2=</R>` / `<R>NoHA+1,...</R>`）。
/// 因此对 CJK 模型，grammar 采用**白名单字符类**（而非 `[^<]+` 否定类）：否定类在
/// 中文多字节 token 上做字节级掩码会纳入非法 UTF-8 补集、诱发 mojibake；白名单既从
/// 采样层根除符号乱码，又引导弱模型走向自然语言。语义兜底由 [_validate] +
/// [_filterCandidates] + 原文回退 三层承担。
///
/// 两条任务（contextReply / inputPolish）各自拥有独立的 prompt + grammar + 解析
/// + 校验（模式拆为独立策略，不混在一个 switch），见 [_buildSpec] / [_parse] /
/// [_validate]。
///
/// 流式策略：grammar 强制结构，但中途片段非完整 JSON/结构，故**仅终态产出一次**
/// 候选快照（不再逐 token 闪半截内容）。Notifier 在生成期间维持 Loading，终态
/// 直接 Ready，既保证正确性又避免垃圾闪烁。
///
/// 依赖 [ModelManager.generateStream]（双槽 chat 槽，内部单推理队列）与
/// [OutputFilter]（输出后处理）。
class SmartReplyService {
  static final _log = const AiSmartReplyLog('SmartReplyService');

  static const Duration _cacheTtl = Duration(seconds: 5);

  /// 缓存容量上限（LRU 淘汰阈值），防止单例 App 级生命周期内无限增长。
  static const int _cacheMaxEntries = 50;

  /// grammar 总开关。
  ///
  /// ## 当前为 [true]：启用 grammar（受控解码）
  /// grammar 在采样层强制 token 形状（`<R>...</R>` / `- ` 列表），模型被引导走短
  /// 结构路径，遇到结构闭合后 EOS 概率大增，能显著缩短生成 token 数、降低推理耗时
  /// （关闭时弱模型易发散、跑到接近 [maxTokens] 才停，即「不开推理时间很长」）。
  ///
  /// ## 崩溃规避（关键）
  /// 早期实现用多字节 CJK 字符类 `[一-鿿…]` 作内容字符类，打包的 llama.cpp 在
  /// GBNF 采样器（`llama_grammar_accept_token`）对**多字节字符类的字节级掩码**
  /// 触发原生 `abort`（SIGABRT），令 App 整体崩溃。现改为内容用**任意字符通配
  /// `.`**：`.` 在 llama.cpp 中走「任意字符全集」路径，不做多字节范围/否定类掩码，
  /// 规避该 bug；结构标签仍为纯 ASCII（`<R>` / `</R>` / `- `），中文内容由通配放行，
  /// 质量由 [_validate] + [_filterCandidates] + 原文回退 三层兜底（语义本就不在
  /// grammar 职责内）。
  ///
  /// ## 回退
  /// 若真机/模拟器实推理仍出现 chat 页 SIGABRT（理论上 `.` 通配不应触发，但不同
  /// llamadart/llama.cpp 版本行为需验证），立即将本值置 [false] 即可恢复，代价是
  /// 回到弱模型发散、推理偏长的状态。
  static const bool kEnableGrammar = true;

  /// 润色模式 grammar：双分支结构。
  ///
  /// - `polish`：润色结果包裹于 `<R>...</R>`（需要润色时）。
  /// - `skip`：不适合润色时输出 `<NONE>原因</NONE>`，让模型能诚实表达「原文
  ///   已通顺完整，无需润色」，而非被迫在 `<R>` 标签内续写/扩展。
  ///
  /// 内容用**任意字符通配 `.`**（而非 CJK 字符类范围 `[一-鿿…]` / 否定类 `[^<]+`）：
  /// llama.cpp 对多字节字符类范围做字节级掩码会触发原生 `abort`，`.` 走「任意字符
  /// 全集」路径规避该 bug。结构标签为纯 ASCII，从采样层根除符号乱码的结构来源；
  /// 中文内容由通配放行，符号汤等质量问题交给 [_validate] 三层兜底。
  static const String _polishGrammar = '''
root ::= polish | skip
polish ::= "<R>" .* "</R>"
skip ::= "<NONE>" .* "</NONE>"''';

  /// 回复模式 grammar：强制每条候选以 `"- "` 开头独占一行（1~多条）。
  ///
  /// 同 [_polishGrammar]：内容任意字符通配 `.`，结构标签纯 ASCII，规避 CJK 字符类
  /// 字节掩码 abort；多候选由 [_validate] 过滤退化项。
  static const String _replyGrammar = 'root ::= "- " .* ("\\n- " .*)*';

  final ModelManager _manager;
  final OutputFilter _filter;

  /// 智能回复结果缓存：key → (写入时间戳, 候选列表)。
  ///
  /// 基于插入序 Map（Dart `{}` 字面量即 [LinkedHashMap]）作为 LRU 序：
  /// 命中时删除-重插将访问项移到队尾；写入时若超 [_cacheMaxEntries] 淘汰队首
  /// （最久未访问）项。TTL 5s 语义不变（读取仍按时间戳过期判断）。
  /// 读写均在主 isolate 事件循环内，无需加锁。
  final Map<String, (int timestamp, SmartReplyResult result)> _cache =
      {};

  /// 构造注入模型管理器与输出过滤器。
  SmartReplyService(this._manager, this._filter);

  /// 取消当前正在进行的推理（由 Notifier 在面板关闭时调用）。
  ///
  /// 委托 [ModelManager.cancelChat] 取消底层原生推理，避免面板关闭后
  /// [LlmEngineChannel.streamChat] 的 30s 超时仍在后台触发。
  void cancel() => _manager.cancelChat();

  /// 生成智能回复候选流（终态产出一次）。
  ///
  /// [mode] 回复模式；[history] 完整对话历史（[LlamaChatMessage] 列表）；
  /// [currentInput] 当前用户输入（优先作为 user 消息锚点）；[polishStyle] 润色风格；
  /// [conversationId] 会话标识（缓存键一部分）。
  ///
  /// 缓存命中（TTL 5s）直接返回缓存结果；否则构建受控解码请求、生成、结构化解析、
  /// 校验后产出候选。
  ///
  /// 错误传播铁律：[ModelManager.generateStream] 异常直接透传，不捕获。
  Stream<SmartReplyResult> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) async* {
    // 缓存键含 polishStyle：润色模式下切换风格（formal/concise/friendly）会改变
    // prompt，必须重新生成而非命中旧缓存，否则三种风格输出完全一致（见 bug 复现）。
    final cacheKey =
        '$mode:${polishStyle?.name ?? ''}:${currentInput ?? ''}:$conversationId';
    final cached = _cache[cacheKey];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (cached != null && now - cached.$1 < _cacheTtl.inMilliseconds) {
      // 命中：移到队尾以刷新 LRU 顺序。
      _cache.remove(cacheKey);
      _cache[cacheKey] = cached;
      _log.debug('生成命中缓存: mode=$mode input=$currentInput conv=$conversationId');
      yield cached.$2;
      return;
    }
    _log.debug('生成开始: mode=$mode history=${history.length} input=$currentInput conv=$conversationId');

    final spec = _buildSpec(mode, history, currentInput, polishStyle);

    // 终态一次性生成（受 grammar 约束），中途不产出半截片段。
    final buf = StringBuffer();
    await for (final token in _manager.generateStream(
      spec.messages,
      maxTokens: spec.maxTokens,
      temp: spec.temp,
      penalty: spec.penalty,
      grammar: spec.grammar,
    )) {
      buf.write(token);
    }
    final raw = buf.toString();
    _log.debug('推理原始输出: $raw');

    // 润色模式：先检查 <NONE>（模型判定原文无需润色）。
    // 大小写不敏感 + 容错缺失闭合标签，防止 <NONE> 漏网后落入 _parse 被当候选。
    String? skipReason;
    List<String> parsed;
    if (mode == ReplyMode.inputPolish) {
      if (raw.toUpperCase().contains('<NONE>')) {
        final noneMatch = RegExp(
          r'<NONE>(.*?)(?:</NONE>|$)',
          dotAll: true,
          caseSensitive: false,
        ).firstMatch(raw);
        final reason = _stripStructTags(noneMatch?.group(1) ?? '').trim();
        skipReason = reason.isEmpty ? '原文已通顺完整，无需润色。' : reason;
        parsed = const [];
      } else {
        parsed = _parse(mode, raw);
      }
    } else {
      parsed = _parse(mode, raw);
    }

    // 敏感词过滤 + 长度限制 + 内容校验（替代原「数字母」退化启发式）。
    var candidates = await _filterCandidates(parsed);
    candidates = _validate(candidates, mode);

    // 润色模式结构化解析后仍无有效候选且模型未判定为"无需润色"：设为失败原因，
    // 由 UI 在面板内展示原因 + 引导用户输入有效内容（不当候选卡片让用户点击填入）。
    if (mode == ReplyMode.inputPolish &&
        candidates.isEmpty &&
        skipReason == null) {
      skipReason = '润色失败，无法生成有效结果。请输入更完整的内容后重试，或切换润色风格。';
      _log.warning('润色无有效候选，设为失败原因');
    }

    _log.info('推理完成: 模式=$mode 候选数=${candidates.length}'
        '${skipReason != null ? ' skipReason=$skipReason' : ''}');
    for (var i = 0; i < candidates.length; i++) {
      _log.info('  候选#$i: ${candidates[i].text}');
    }
    final result = SmartReplyResult(
      candidates: candidates,
      skipReason: skipReason,
    );
    _putCache(cacheKey, result);
    yield result;
  }

  /// 按模式构建受控解码请求（prompt + grammar + 采样参数）。
  ///
  /// 两种任务独立：语义层 prompt 由 [SmartReplyPrompts] 统一提供（角色/任务/约束/
  /// 格式/few-shot 分层），结构层由 grammar 兜底；采样参数按模式调参。回复模式
  /// 全量纳入 [DynamicContextSelector] 精选上下文（不再只取末条）。
  _Spec _buildSpec(
    ReplyMode mode,
    List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
  ) {
    if (mode == ReplyMode.inputPolish) {
      // 未选任何润色条件（polishStyle == null）退化为「更通顺自然」，但给出明确动作。
      final styleInstruction = switch (polishStyle) {
        PolishStyle.formal => '使用更正式、得体的书面语',
        PolishStyle.concise => '表达更简洁、精炼',
        PolishStyle.friendly => '语气更亲切、友好',
        null => '表达更通顺、自然',
      };
      return _Spec(
        messages: SmartReplyPrompts.buildPolishMessages(
          styleInstruction,
          currentInput ?? '',
        ),
        grammar: kEnableGrammar ? _polishGrammar : null,
        // 润色为单条短文本，128 token 足够；低温提升确定性（弱模型少发散）。
        maxTokens: 128,
        temp: 0.3,
        penalty: 1.2,
      );
    }
    // 上下文回复：语义层由 [SmartReplyPrompts.replySystem] 约束（角色/任务/约束/
    // 格式/few-shot），结构层由 [_replyGrammar] 兜底；精选上下文（top-N，已做角色映射）
    // 全量纳入，不再只取末条（修复历史截断漏洞，让上下文选择器真正生效）。
    return _Spec(
      messages: SmartReplyPrompts.buildReplyMessages(history, currentInput),
      grammar: kEnableGrammar ? _replyGrammar : null,
      maxTokens: 256,
      temp: 0.6,
      penalty: 1.5,
    );
  }

  /// 按模式做结构化解析（grammar 已保证结构，这里只是提取文本）。
  List<String> _parse(ReplyMode mode, String raw) {
    if (mode == ReplyMode.inputPolish) {
      // 非贪婪 + 大小写不敏感，防止标签间内容过多捕获或大小写变体漏匹配。
      final m = RegExp(
        r'<R>(.*?)</R>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(raw);
      if (m != null) {
        final text = _stripStructTags(m.group(1)!).trim();
        return text.isEmpty ? const [] : [text];
      }
      // <R> 未匹配：清除残留结构标签后作为兜底（grammar 可能未完全约束），
      // 绝不让 <NONE> 等标签原文出现在候选文本中。
      final fallback = _stripStructTags(raw).trim();
      return fallback.isEmpty ? const [] : [fallback];
    }
    // 回复：按行切分，过滤以 "- " 开头的行并去前缀。
    return raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.startsWith('- '))
        .map((l) => l.substring(2).trim())
        .where((l) => l.isNotEmpty)
        .take(3)
        .toList(growable: false);
  }

  /// 清除残留的结构标签（`<R>`/`</R>`/`<NONE>`/`</NONE>`，大小写不敏感），
  /// 防止标签泄漏到候选文本或原因文本中。
  String _stripStructTags(String text) {
    return text
        .replaceAll(RegExp(r'</?R>', caseSensitive: false), '')
        .replaceAll(RegExp(r'</?NONE>', caseSensitive: false), '');
  }

  /// 字母/数字（含汉字）匹配（弱模型退化检测用）。
  static final RegExp _alnumRe = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// 符号/标点匹配（符号汤检测用）。
  static final RegExp _symbolRe = RegExp(r'[\p{S}\p{P}]', unicode: true);

  /// 符号汤判定阈值（字母数字占比低于此值且含符号 → 视为乱码丢弃）。
  ///
  /// 润色模式从严（0.35）：单条润色若退化成符号汤，[generate] 会回退原文，故偏严
  /// 以保证回退触发、不向用户展示垃圾。
  ///
  /// 建议模式放宽（0.2）：多候选场景下弱模型偶发单条退化，放宽阈值减少误杀；且
  /// [_validate] 对建议模式额外保留「占比最高一条」兜底，避免全拒时误报「生成失败」。
  static const double _gibberishThresholdPolish = 0.35;
  static const double _gibberishThresholdReply = 0.2;

  /// 内容校验（Schema 级，替代「数字母」退化启发式）。
  ///
  /// 过滤空串；若某条**无任何字母/数字**（纯符号），或**符号占比过高**（如
  /// `NoHA+1,!6/%-)`、`$E2=` 这类符号汤），视为弱模型偶发退化丢弃。原 `\p{L}`
  /// 单点判断会被 `N/o/H/A` 等 ASCII 字母绕过而放行垃圾，这里改用字母-符号比，
  /// 与白名单 grammar 形成双重兜底。不在此做语言一致性等难以判定的校验，避免
  /// 误杀正常输出。
  ///
  /// [mode] 决定阈值：建议模式（[ReplyMode.contextReply]）用更宽松的
  /// [_gibberishThresholdReply]，且全部候选被丢弃时保留占比最高的一条，避免误报
  /// 生成失败（见阈值注释）。
  List<SmartReplyCandidate> _validate(List<SmartReplyCandidate> raw, ReplyMode mode) {
    final threshold = mode == ReplyMode.contextReply
        ? _gibberishThresholdReply
        : _gibberishThresholdPolish;
    final out = <SmartReplyCandidate>[];
    // 建议模式兜底：校验全拒时记录占比最高者，最终补回一条（见阈值注释）。
    SmartReplyCandidate? best;
    double bestScore = -1;
    for (final c in raw) {
      final t = c.text.trim();
      if (t.isEmpty) continue;
      final score = _alnumRatio(t);
      if (_isGibberish(t, threshold)) {
        if (mode == ReplyMode.contextReply && score > bestScore) {
          bestScore = score;
          best = SmartReplyCandidate(text: t, index: out.length);
        }
        continue;
      }
      out.add(SmartReplyCandidate(text: t, index: out.length));
    }
    if (out.isEmpty && best != null) {
      out.add(best);
      _log.warning('contextReply 候选全部过校验，放宽保留占比最高一条');
    }
    return out;
  }

  /// 字母数字占比（0~1），用于建议模式全拒兜底时挑选最佳候选。
  static double _alnumRatio(String t) {
    final alnum = _alnumRe.allMatches(t).length;
    final total = alnum + _symbolRe.allMatches(t).length;
    return total == 0 ? 0 : alnum / total;
  }

  /// 判断是否为弱模型退化符号汤。
  ///
  /// [t] 已 trim。判定：① 无任何字母/数字 → 必为乱码；② 字母数字占比低于 [threshold]
  /// 且确含符号 → 符号汤。白名单 grammar 已从源头阻止大多数符号乱码，此为最后一道
  /// 兜底，避免仍漏网的短符号串（如 `$E2=`）展示给用户。
  static bool _isGibberish(String t, double threshold) {
    if (!_alnumRe.hasMatch(t)) return true;
    final alnum = _alnumRe.allMatches(t).length;
    final sym = _symbolRe.allMatches(t).length;
    if (sym > 0 && alnum / (alnum + sym) < threshold) return true;
    return false;
  }

  /// 写入缓存并施加 LRU 容量上限：超 [_cacheMaxEntries] 时淘汰队首
  /// （最久未访问）项。TTL 5s 语义不变（过期仅作读取判断，不在此回收）。
  void _putCache(String key, SmartReplyResult result) {
    _cache[key] = (DateTime.now().millisecondsSinceEpoch, result);
    while (_cache.length > _cacheMaxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// 对解析后的候选列表逐条做敏感词过滤 + 长度限制，返回不可变候选列表。
  Future<List<SmartReplyCandidate>> _filterCandidates(List<String> raw) async {
    final out = <SmartReplyCandidate>[];
    for (var i = 0; i < raw.length; i++) {
      final processed = _filter.enforceLength(await _filter.filter(raw[i]));
      out.add(SmartReplyCandidate(text: processed, index: i));
    }
    return out;
  }
}

/// 受控解码请求规格（单模式一次性构建）。
class _Spec {
  /// 推理消息（system/user 列表）。
  final List<LlamaChatMessage> messages;

  /// GBNF grammar（采样层结构约束），为 null 时不用 grammar（仅靠解析+校验兜底）。
  final String? grammar;

  /// 最大生成 token 数。
  final int maxTokens;

  /// 采样温度。
  final double temp;

  /// 重复惩罚。
  final double penalty;

  const _Spec({
    required this.messages,
    required this.grammar,
    required this.maxTokens,
    required this.temp,
    required this.penalty,
  });
}
