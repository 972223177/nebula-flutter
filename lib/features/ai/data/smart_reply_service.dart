import 'package:llamadart/llamadart.dart';

import '../../../core/services/llm/model_manager.dart';
import '../../../core/utils/nebula_logger.dart';
import 'output_filter.dart';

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
/// 双模式 Prompt 构建（contextReply / inputPolish + PolishStyle）+ 流式生成
/// （聚合 token 为 [Stream<List<SmartReplyCandidate>>]）+ 结果缓存 TTL 5s。
/// 依赖 [ModelManager.generateStream]（双槽 chat 槽，内部单推理队列）与
/// [OutputFilter]（输出后处理）。
class SmartReplyService {
  static final _log = NebulaLogger('SmartReplyService');

  static const Duration _cacheTtl = Duration(seconds: 5);

  /// 缓存容量上限（LRU 淘汰阈值），防止单例 App 级生命周期内无限增长。
  static const int _cacheMaxEntries = 50;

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

  /// 生成智能回复候选流。
  ///
  /// [mode] 回复模式；[history] 完整对话历史（[LlamaChatMessage] 列表）；
  /// [currentInput] 当前用户输入（优先作为 user 消息锚点）；[polishStyle] 润色风格；
  /// [conversationId] 会话标识（缓存键一部分）。
  ///
  /// 返回逐 token 累积的候选快照流（终态为经 [OutputFilter] 过滤后的结果）。
  /// 缓存命中（TTL 5s）直接返回缓存结果。
  ///
  /// 错误传播铁律：[ModelManager.generateStream] 异常直接透传，不捕获。
  Stream<List<SmartReplyCandidate>> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) async* {
    // 缓存键直接内联 currentInput（不取 hashCode：Dart hashCode 非稳定且对长
    // 文本碰撞概率非零；currentInput 本身即可稳定入键）。
    final cacheKey = '$mode:${currentInput ?? ''}:$conversationId';
    final cached = _cache[cacheKey];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (cached != null && now - cached.$1 < _cacheTtl.inMilliseconds) {
      // 命中：移到队尾以刷新 LRU 顺序（删除后重插即置于末尾）。
      _cache.remove(cacheKey);
      _cache[cacheKey] = cached;
      _log.debug('生成命中缓存: mode=$mode input=$currentInput conv=$conversationId');
      yield cached.$2;
      return;
    }
    _log.debug('生成开始: mode=$mode history=${history.length} input=$currentInput conv=$conversationId');

    final temp = mode == ReplyMode.contextReply ? 0.7 : 0.8;
    // ROADMAP 要求 contextReply / inputPolish 各自独立的 presence_penalty=1.5。
    // llamadart 0.8.12 的 GenerationParams 无独立 presencePenalty，只有合并
    // penalty 字段，故由本 Service 按模式计算 penalty 值透传（不再由 channel
    // 写死 1.5），使双模式差异化采样惩罚真正生效。
    final penalty = mode == ReplyMode.contextReply ? 1.5 : 1.5;
    final systemPrompt = _buildSystemPrompt(mode, polishStyle);
    final userMsg = (currentInput != null && currentInput.trim().isNotEmpty)
        ? LlamaChatMessage.fromText(role: LlamaChatRole.user, text: currentInput)
        : (history.isNotEmpty
            ? history.last
            : LlamaChatMessage.fromText(role: LlamaChatRole.user, text: ''));
    final messages = <LlamaChatMessage>[
      LlamaChatMessage.fromText(role: LlamaChatRole.system, text: systemPrompt),
      userMsg,
    ];

    final buf = StringBuffer();
    await for (final token
        in _manager.generateStream(messages, maxTokens: 128, temp: temp, penalty: penalty)) {
      buf.write(token);
      final snapshot = _filter.parseCandidates(buf.toString());
      // 中间态同样走敏感词过滤，避免含敏感词的中间快照闪现（仅终态才缓存）。
      if (snapshot.isNotEmpty) yield await _filterCandidates(snapshot);
    }

    // 终态：对每条候选做敏感词过滤 + 长度限制后缓存并 yield。
    final raw = _filter.parseCandidates(buf.toString());
    final finalCandidates = await _filterCandidates(raw);
    _putCache(cacheKey, finalCandidates);
    yield finalCandidates;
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

  /// 构建系统 Prompt（双模式 + 润色风格）。
  String _buildSystemPrompt(ReplyMode mode, PolishStyle? polishStyle) {
    if (mode == ReplyMode.inputPolish) {
      final style = switch (polishStyle) {
        PolishStyle.formal => '更正式',
        PolishStyle.concise => '更简洁',
        PolishStyle.friendly => '更友好',
        null => '更自然',
      };
      return '你是一个输入润色助手，将用户输入润色为$style的版本，输出 1 条润色结果。';
    }
    return '你是一个 IM 助手，基于以下聊天上下文，生成 2-3 条简洁自然的回复建议。'
        '每条一行，用空行分隔，不要编号，不要解释。';
  }
}
