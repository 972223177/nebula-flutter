import 'dart:async';

import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/prompts.dart';

/// 智能回复模式。
enum ReplyMode {
  /// 上下文回复（基于聊天历史生成 2-3 条建议）。
  contextReply,

  /// 输入润色（将用户输入润色后输出 1 条）。
  ///
  /// Phase 1b 起，输入润色不再经本服务：由 [PolishSkill]（Schema 驱动）接管，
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
/// 设计核心：**输出契约（Output Contract）** -- 语义层 prompt 约束角色/意图/格式，
/// 解析层兜底结构（按行切分 + `- ` 前缀过滤）。
///
/// ## Phase 1b 调整
/// 输入润色路径（`<R>/<NONE>` 标签解析）已**整体迁移至 [PolishSkill]**（core
/// Skill + Schema 驱动，根除标签泄漏）。本服务现在**只负责上下文回复**，prompt +
/// 解析 + 校验逻辑保持原样，仅移除原 inputPolish 分支。
///
/// ## 接线（gsd1.4 全部接线）
/// 本服务经 [LlmRuntime] 统一推理通道：本地走 `LlamadartRuntime`，云端走
/// `CustomRuntime`/`AnthropicRuntime`。调用方（[SmartReplyNotifier]）经
/// `activeLlmRuntimeProvider` 解析当前激活 runtime 并注入本服务，实现「切云端
/// 即走云端推理」的接线闭环。
///
/// grammar 约束已移除（[LlmRuntime.generate] 不接受 grammar 参数）：语义层由
/// [SmartReplyPrompts.replySystem] 约束输出格式（每条 `- ` 开头），解析层
/// [_parse] 兜底过滤不符合格式的行，[_validate] 兜底过滤符号汤。本地路径失去
/// 采样层 GBNF 硬约束，但 prompt + 解析 + 校验三层兜底足够可靠，且云端本来
/// 就不支持 grammar，统一行为更一致。
///
/// 流式策略：仅终态产出一次候选快照（不再逐 token 闪半截内容）。Notifier 在
/// 生成期间维持 Loading，终态直接 Ready。
///
/// 依赖 [LlmRuntime.generate]（本地/云端统一推理）与 [OutputFilter]（输出后处理）。
class SmartReplyService {
  static final _log = const AiSmartReplyLog('SmartReplyService');

  final LlmRuntime _runtime;
  final OutputFilter _filter;

  /// 构造注入 LLM 运行时与输出过滤器。
  SmartReplyService(this._runtime, this._filter);

  /// 取消当前正在进行的推理（由 Notifier 在面板关闭时调用）。
  ///
  /// 委托 [LlmRuntime.cancel] 取消底层推理（本地取消原生引擎流，云端取消
  /// HTTP 请求），避免面板关闭后在途推理泄漏。
  void cancel() => _runtime.cancel();

  /// 生成上下文回复候选流（终态产出一次）。
  ///
  /// [mode] 回复模式（Phase 1b 起仅 [ReplyMode.contextReply] 实际经此路径；
  /// [ReplyMode.inputPolish] 由 [PolishSkill] 接管，调用方不应传该值）；
  /// [history] 完整对话历史（[LlamaChatMessage] 列表）；[currentInput] 当前用户
  /// 输入（优先作为 user 消息锚点）；[conversationId] 会话标识。
  ///
  /// 错误传播铁律：[LlmRuntime.generate] 异常直接透传，不捕获。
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

    // 经 LlmRuntime 统一推理通道（本地/云端一致）。
    // LlamaChatMessage -> ChatMessage 转换：LlmRuntime 用 core 轻量 ChatMessage，
    // SmartReplyPrompts 仍产出 llamadart LlamaChatMessage（角色枚举语义等价）。
    final chatMessages = spec.messages
        .map((m) => ChatMessage(role: m.role.name, content: m.content))
        .toList();

    // 终态一次性生成，中途不产出半截片段。
    final buf = StringBuffer();
    await for (final token in _runtime.generate(
      messages: chatMessages,
      maxTokens: spec.maxTokens,
      temp: spec.temp,
      penalty: spec.penalty,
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

  /// 按模式构建受控解码请求（prompt + 采样参数）。
  ///
  /// 语义层 prompt 由 [SmartReplyPrompts] 统一提供（角色/任务/约束/格式/
  /// few-shot 分层）；采样参数按模式调参。上下文回复全量纳入
  /// [DynamicContextSelector] 精选上下文（不再只取末条）。
  _Spec _buildSpec(
    ReplyMode mode,
    List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
  ) {
    // 上下文回复：语义层由 [SmartReplyPrompts.replySystem] 约束（角色/任务/约束/
    // 格式/few-shot），精选上下文（top-N，已做角色映射）全量纳入。
    // 2026-08-29 修复：云端推理模型（DeepSeek R1 系）思考链吃 token，256 会被
    // 截断致候选为空，按 runtime 分层放大（本地弱模型 256 保持原行为）。
    return _Spec(
      messages: SmartReplyPrompts.buildReplyMessages(history, currentInput),
      maxTokens: llmMaxTokens(_runtime),
      temp: 0.6,
      penalty: 1.5,
    );
  }

  /// 按模式做结构化解析（prompt 已约束格式，这里提取文本）。
  List<String> _parse(ReplyMode mode, String raw) {
    final lines = raw.split('\n').map((l) => l.trim()).toList();
    // 优先 `- ` 前缀行（模型遵循 prompt 格式的常规路径）。
    final prefixed = lines
        .where((l) => l.startsWith('- '))
        .map((l) => l.substring(2).trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (prefixed.isNotEmpty) {
      return prefixed.take(3).toList(growable: false);
    }
    // 兜底：弱模型不遵循 `- ` 前缀（本地 0.5B 常见）时，按行切分的非空行
    // 直接作候选。垃圾行由 [_validate] 的空串/符号汤过滤 + 全拒保留最高分兜底。
    // 2026-08-29 修复：此前只认 `- ` 前缀，minicpm5 输出自由文本 → 候选恒为 0。
    return lines.where((l) => l.isNotEmpty).take(3).toList(growable: false);
  }

  /// 字母/数字（含汉字）匹配（弱模型退化检测用）。
  static final RegExp _alnumRe = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// 符号/标点匹配（符号汤检测用）。
  static final RegExp _symbolRe = RegExp(r'[\p{S}\p{P}]', unicode: true);

  /// 符号汤判定阈值（字母数字占比低于此值且含符号 -> 视为乱码丢弃）。
  ///
  /// 建议模式放宽（0.2）：多候选场景下弱模型偶发单条退化，放宽阈值减少误杀；且
  /// [_validate] 对建议模式额外保留「占比最高一条」兜底，避免全拒时误报「生成失败」。
  static const double _gibberishThresholdReply = 0.2;

  /// 内容校验（Schema 级，替代「数字母」退化启发式）。
  ///
  /// 过滤空串；若某条**无任何字母/数字**（纯符号），或**符号占比过高**（如
  /// `NoHA+1,!6/%-)`、`$E2=` 这类符号汤），视为弱模型偶发退化丢弃。原 `\p{L}`
  /// 单点判断会被 `N/o/H/A` 等 ASCII 字母绕过而放行垃圾，这里改用字母-符号比。
  /// 不在此做语言一致性等难以判定的校验，避免误杀正常输出。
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
  /// [t] 已 trim。判定：① 无任何字母/数字 -> 必为乱码；② 字母数字占比低于 [threshold]
  /// 且确含符号 -> 符号汤。此为最后一道兜底，避免仍漏网的短符号串（如 `$E2=`）
  /// 展示给用户。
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

  /// 最大生成 token 数。
  final int maxTokens;

  /// 采样温度。
  final double temp;

  /// 重复惩罚。
  final double penalty;

  const _Spec({
    required this.messages,
    required this.maxTokens,
    required this.temp,
    required this.penalty,
  });
}
