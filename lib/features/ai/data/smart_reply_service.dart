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
  /// ## 当前为 [false]：禁用 grammar
  /// 启用 grammar（[true]）会在推理采样阶段走 llama.cpp 的 GBNF 约束采样器
  /// （`llama_grammar_accept_token`）。当前打包的 llama.cpp 在本机推理时，对
  /// [_polishGrammar]/[_replyGrammar] 中**多字节 CJK 字符类**做字节级掩码时
  /// 触发原生 `abort`（SIGABRT），直接令 App 整体崩溃（chat 页任何一次 AI 生成
  /// 必崩）。该崩溃发生在原生层、Dart 无法 catch，故暂以 [false] 关闭，由
  /// [_validate] + [_filterCandidates] + 原文回退 三层承担质量兜底。
  ///
  /// ## 重新启用前的必要条件
  /// 不能直接恢复 [true]。需在原生层确认 llama.cpp 版本对「多字节字符类的 GBNF
  /// 范围/字节掩码」兼容（或改用纯 ASCII 结构标签 + 自由文本内容、由 [_validate]
  /// 兜底），并通过真机/模拟器实推理验证不再 abort 后，方可重新打开。
  ///
  /// 设计意图说明（供恢复时参考）：grammar 是「采样层硬约束」，弱模型绕不开——
  /// 一旦关闭，退化输出（如 qwen3 在润色 prompt 上偶发的 `@` 重复）会直接穿透
  /// [_validate] 被判为乱码，最终触发原文回退（表现为「只能输出最初文本」）。
  /// 历史上的 mojibake 根因（否定字符类 `[^<]+` 在中文多字节上的字节级掩码）已由
  /// CJK 白名单 [(_polishGrammar)/(_replyGrammar)] 修复，但多字节字符类的字节掩码
  /// 在原生层仍不稳定，故当前关闭。
  static const bool _useGrammar = false;

  /// 润色模式 grammar：强制单条文本包裹于 `<R>...</R>`。
  ///
  /// 关键修正：内容字符类从原先的否定式 `[^<]+` 改为 **CJK 白名单**
  /// `[一-鿿a-zA-Z0-9 …]`。原因：llama.cpp 对 `[^<]+` 这类「否定字符类 + 无界
  /// 重复」在中文多字节 token 上做字节级掩码时，否定类的「UTF-8 补集」会纳入非法
  /// 字节序列，诱发 mojibake（即日志 `<R>$E2=</R>` / `<R>NoHA+1,...</R>` 的根因）。
  /// 白名单只允许合法 CJK / 字母 / 数字 / 常用标点，既从采样层根除符号乱码，又引导
  /// 弱模型走向自然语言。半角 `!?` 等被排除（中文用全角 `！？`），以挡住观测到的
  /// 符号汤；闭合标签 `<` `>` 天然不在白名单内。
  static const String _polishGrammar = 'root ::= "<R>" text "</R>"\n'
      'text ::= [一-鿿a-zA-Z0-9 ，。！？、：；…—（）【】《》\'’，.:()]+';

  /// 回复模式 grammar：强制每条候选以 `"- "` 开头独占一行（1~多条）。
  ///
  /// 同 [_polishGrammar] 的 CJK 白名单修正，避免 `[^\n]+` 的否定类乱码；内容字符类
  /// 额外保留 `-`（行内可能含连字符，如「微信-123」）。
  static const String _replyGrammar = 'root ::= "- " line ("\\n- " line)*\n'
      'line ::= [一-鿿a-zA-Z0-9 ，。！？、：；…—（）【】《》\'’，.:()-]+';

  final ModelManager _manager;
  final OutputFilter _filter;

  /// 智能回复结果缓存：key → (写入时间戳, 候选列表)。
  ///
  /// 基于插入序 Map（Dart `{}` 字面量即 [LinkedHashMap]）作为 LRU 序：
  /// 命中时删除-重插将访问项移到队尾；写入时若超 [_cacheMaxEntries] 淘汰队首
  /// （最久未访问）项。TTL 5s 语义不变（读取仍按时间戳过期判断）。
  /// 读写均在主 isolate 事件循环内，无需加锁。
  final Map<String, (int timestamp, List<SmartReplyCandidate> result)> _cache =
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
  Stream<List<SmartReplyCandidate>> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) async* {
    // 缓存键直接内联 currentInput（稳定入键，不取 hashCode）。
    final cacheKey = '$mode:${currentInput ?? ''}:$conversationId';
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

    // 结构化解析（受 grammar 保证，不会失败，只可能为空）。
    final parsed = _parse(mode, raw);
    // 敏感词过滤 + 长度限制 + 内容校验（替代原「数字母」退化启发式）。
    var candidates = await _filterCandidates(parsed);
    candidates = _validate(candidates, mode);

    // 润色模式结构化解析后仍无有效候选：回退原文（绝不给用户看空 / 乱码）。
    // 这是最后一道路德护栏，正常情况下 grammar 已确保至少 1 条有效文本。
    if (mode == ReplyMode.inputPolish && candidates.isEmpty) {
      if (currentInput != null && currentInput.trim().isNotEmpty) {
        candidates = [SmartReplyCandidate(text: currentInput.trim(), index: 0)];
        _log.warning('润色无有效候选，回退原文: input=$currentInput');
      }
    }

    _log.info('推理完成: 模式=$mode 候选数=${candidates.length}');
    for (var i = 0; i < candidates.length; i++) {
      _log.info('  候选#$i: ${candidates[i].text}');
    }
    _putCache(cacheKey, candidates);
    yield candidates;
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
        grammar: _useGrammar ? _polishGrammar : null,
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
      grammar: _useGrammar ? _replyGrammar : null,
      maxTokens: 256,
      temp: 0.6,
      penalty: 1.5,
    );
  }

  /// 按模式做结构化解析（grammar 已保证结构，这里只是提取文本）。
  List<String> _parse(ReplyMode mode, String raw) {
    if (mode == ReplyMode.inputPolish) {
      final m = RegExp(r'<R>(.*)</R>', dotAll: true).firstMatch(raw);
      final text = m?.group(1)?.trim() ?? raw.trim();
      return text.isEmpty ? const [] : [text];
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
  void _putCache(String key, List<SmartReplyCandidate> candidates) {
    _cache[key] = (DateTime.now().millisecondsSinceEpoch, candidates);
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
