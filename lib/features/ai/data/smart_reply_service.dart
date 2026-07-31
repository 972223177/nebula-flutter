import 'dart:async';

import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/prompts.dart';

/// 智能回复模式。
enum ReplyMode {
  /// 上下文回复（基于聊天历史生成 2-3 条建议）。
  contextReply,

  /// 输入润色（将用户输入润色后输出 1 条）。
  ///
  /// ⚠️ Phase 1b 起，输入润色不再经本服务：由 [PolishSkill]（Schema 驱动）接管，
  /// 以消除 `<R>/<NONE>` 标签泄漏。本枚举值保留供 UI / Notifier 状态机区分模式。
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
/// 携带候选列表与可选的「润色跳过原因」。[skipReason] 仅由 [PolishSkill] 经
/// Notifier 注入（见 [SmartReplyReady.skipReason]）；本服务自 Phase 1b 起只服务
/// 上下文回复，不再产出 [skipReason]。
class SmartReplyResult {
  /// 候选列表。
  final List<SmartReplyCandidate> candidates;

  /// 润色跳过原因（仅 inputPolish 模式经 Skill 路径注入；本服务恒为 null）。
  final String? skipReason;

  const SmartReplyResult({required this.candidates, this.skipReason});
}

/// 智能回复服务（SVC-02，Phase 1b 仅服务上下文回复）。
///
/// 设计核心：**输出契约（Output Contract）** —— 通过 GBNF grammar 在采样层约束
/// token 形状，替代原先对自由文本逐 token 正则解析的脆弱做法。
///
/// ## Phase 1b 调整
/// 输入润色路径（`<R>/<NONE>` 标签解析）已**整体迁移至 [PolishSkill]**（core
/// Skill + Schema 驱动，根除标签泄漏）。本服务现在**只负责上下文回复**，prompt +
/// 解析 + 校验逻辑保持原样，仅移除原 inputPolish 分支。
///
/// grammar 只管**结构**，管不了**语义**——弱模型即便在合规结构内也可能吐符号乱码。
/// 因此对 CJK 模型，grammar 采用**白名单字符类**（而非否定类）：否定类在多字节
/// token 上做字节级掩码会诱发 mojibake；白名单既从采样层根除符号乱码，又引导弱
/// 模型走向自然语言。语义兜底由 [_validate] + [_filterCandidates] 三层承担。
///
/// 流式策略：grammar 强制结构，但中途片段非完整 JSON/结构，故**仅终态产出一次**
/// 候选快照（不再逐 token 闪半截内容）。Notifier 在生成期间维持 Loading，终态
/// 直接 Ready。
///
/// 依赖 [ModelManager.generateStream]（双槽 chat 槽，内部单推理队列）与
/// [OutputFilter]（输出后处理）。
class SmartReplyService {
  static final _log = const AiSmartReplyLog('SmartReplyService');

  /// grammar 总开关（见原设计注释：`.` 通配规避 llama.cpp 多字节字符类 SIGABRT）。
  static const bool kEnableGrammar = true;

  /// 回复模式 grammar：强制每条候选以 `"- "` 开头独占一行（1~多条）。
  ///
  /// 内容任意字符通配 `.`，结构标签纯 ASCII，规避 CJK 字符类字节掩码 abort；
  /// 多候选由 [_validate] 过滤退化项。
  static const String _replyGrammar = 'root ::= "- " .* ("\\n- " .*)*';

  final ModelManager _manager;
  final OutputFilter _filter;

  /// 构造注入模型管理器与输出过滤器。
  SmartReplyService(this._manager, this._filter);

  /// 取消当前正在进行的推理（由 Notifier 在面板关闭时调用）。
  ///
  /// 委托 [ModelManager.cancelChat] 取消底层原生推理，避免面板关闭后
  /// [LlmEngineChannel.streamChat] 的 30s 超时仍在后台触发。
  void cancel() => _manager.cancelChat();

  /// 生成上下文回复候选流（终态产出一次）。
  ///
  /// [mode] 回复模式（Phase 1b 起仅 [ReplyMode.contextReply] 实际经此路径；
  /// [ReplyMode.inputPolish] 由 [PolishSkill] 接管，调用方不应传该值）；
  /// [history] 完整对话历史（[LlamaChatMessage] 列表）；[currentInput] 当前用户
  /// 输入（优先作为 user 消息锚点）；[conversationId] 会话标识。
  ///
  /// 错误传播铁律：[ModelManager.generateStream] 异常直接透传，不捕获。
  Stream<SmartReplyResult> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) async* {
    // Phase 1b 起输入润色由 PolishSkill 接管，本服务仅服务上下文回复。
    assert(mode == ReplyMode.contextReply,
        'SmartReplyService.generate 仅支持 ReplyMode.contextReply；inputPolish 应走 PolishSkill');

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

    final parsed = _parse(mode, raw);

    // 敏感词过滤 + 长度限制 + 内容校验（替代原「数字母」退化启发式）。
    var candidates = await _filterCandidates(parsed);
    candidates = _validate(candidates, mode);

    _log.info('推理完成: 模式=$mode 候选数=${candidates.length}');
    for (var i = 0; i < candidates.length; i++) {
      _log.info('  候选#$i: ${candidates[i].text}');
    }
    yield SmartReplyResult(candidates: candidates);
  }

  /// 按模式构建受控解码请求（prompt + grammar + 采样参数）。
  ///
  /// 两种任务独立：语义层 prompt 由 [SmartReplyPrompts] 统一提供（角色/任务/约束/
  /// 格式/few-shot 分层），结构层由 grammar 兜底；采样参数按模式调参。上下文回复
  /// 全量纳入 [DynamicContextSelector] 精选上下文（不再只取末条）。
  _Spec _buildSpec(
    ReplyMode mode,
    List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
  ) {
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
  /// 建议模式放宽（0.2）：多候选场景下弱模型偶发单条退化，放宽阈值减少误杀；且
  /// [_validate] 对建议模式额外保留「占比最高一条」兜底，避免全拒时误报「生成失败」。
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
    final threshold = _gibberishThresholdReply;
    final out = <SmartReplyCandidate>[];
    // 建议模式兜底：校验全拒时记录占比最高者，最终补回一条（见阈值注释）。
    SmartReplyCandidate? best;
    double bestScore = -1;
    for (final c in raw) {
      final t = c.text.trim();
      if (t.isEmpty) continue;
      final score = _alnumRatio(t);
      if (_isGibberish(t, threshold)) {
        if (score > bestScore) {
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
