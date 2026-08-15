import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';

/// 会话内运行时记忆窗口（T8）。
///
/// ## 职责边界（与 T7 表 SSOT 严格分离）
///
/// - **持久化 SSOT** = `assistantSessionMessages` 表，经由 [AssistantSessionRepo]
///   单源落盘（T7 已建）。本 Store **绝不**自行维护第二份 DB 副本或直写 Drift。
/// - 本 Store 只持有 **易失的运行时窗口**：
///   1. `recent` —— 最近 N 条消息（用于即时上下文，避免每次都读全表）。
///   2. `pinnedIds` —— 用户钉住的记忆锚点 id 集合（仅 id，内容经 Repo 读回）。
///   3. `retrievalAnchor` —— 全量历史视图（RAG 检索候选），从 Repo 懒加载。
///
/// ## 写路径纪律（禁止双源）
///
/// 任何新增消息必须先 `append()`（入 Store 窗口）**且**经 [AssistantSessionRepo]
/// 落盘；二者在同一方法内顺序完成，保证 Store 窗口与 DB 永远一致。Store 不提供
/// 「只更新内存不落盘」的旁路，杜绝双源漂移。
///
/// ## 生命周期
///
/// 按 session 维度创建/销毁（Notifier 持有），切 session 即重建，天然无跨会话串扰。
class InSessionMemoryStore {
  final AssistantSessionStore _repo;
  final String sessionId;
  final int recentWindowSize;

  /// 易失最近窗口（时间升序：最早→最新）。
  final List<AssistantSessionMessage> _recent = [];

  /// 钉住的消息 id 集合（记忆锚点）。
  final Set<String> _pinnedIds = {};

  /// 检索锚点是否已从 DB 加载（懒加载标记）。
  bool _anchorLoaded = false;
  List<AssistantSessionMessage> _anchor = [];

  InSessionMemoryStore(
    this._repo, {
    required this.sessionId,
    this.recentWindowSize = 40,
  });

  /// 当前最近窗口（拷贝，非 unmodifiable 视图）。
  ///
  /// 返回 [List.of] 而非 `List.unmodifiable` 可避免调用方在遍历 `recent` 时，
  /// 另一处 `append` 修改 `_recent` 导致 `ConcurrentModificationError`（D-09）。
  List<AssistantSessionMessage> get recent => List.of(_recent);

  /// 钉住的消息 id（不可变视图）。
  Set<String> get pinnedIds => Set.unmodifiable(_pinnedIds);

  /// 追加一条消息：入内存窗口 + 落盘 DB（单源写入，禁止双源漂移）。
  Future<void> append(AssistantSessionMessage message) async {
    assert(message.sessionId == sessionId,
        '消息 sessionId 必须与 Store 绑定 session 一致');
    _recent.add(message);
    _trimRecent();
    // 锚点若已加载，同步追加，保持内存视图与 DB 一致。
    if (_anchorLoaded) _anchor.add(message);
    await _repo.appendMessage(message);
  }

  /// 批量追加（流式回复分片合并后调用）。
  Future<void> appendAll(List<AssistantSessionMessage> messages) async {
    for (final m in messages) {
      assert(m.sessionId == sessionId,
          '消息 sessionId 必须与 Store 绑定 session 一致');
      _recent.add(m);
      if (_anchorLoaded) _anchor.add(m);
    }
    _trimRecent();
    await _repo.appendMessages(messages);
  }

  /// 历史压缩后重建最近窗口（2026-08-15）。
  ///
  /// 压缩（[ContextCompressor.compressIfNeeded]）把旧消息替换为摘要 + 保留最近
  /// 若干条，结果已由调用方经 [AssistantSessionRepo] 落盘 DB（SSOT 仍为 DB）。
  /// 本方法只同步**易失的运行时窗口**（[recent] / [_anchor] 缓存），不落盘、
  /// 不产生第二份数据源——压缩前的原始消息已在 DB 被覆盖，窗口必须跟随，否则
  /// ReAct 历史注入（[AssistantService.processMessageStream] 读 [recent]）会继续
  /// 注入已压缩的原始全量历史（信息重复 + token 超预算）。
  void replaceRecent(List<AssistantSessionMessage> messages) {
    _recent
      ..clear()
      ..addAll(messages.take(recentWindowSize));
    // 锚点若已加载，同步替换为压缩后全量（与 DB 一致）。
    if (_anchorLoaded) {
      _anchor
        ..clear()
        ..addAll(messages);
    }
  }

  /// 钉住一条消息作为记忆锚点（持久化于 DB 的既有行，仅记录 id 于 Store）。
  void pin(String messageId) => _pinnedIds.add(messageId);

  /// 取消钉住。
  void unpin(String messageId) => _pinnedIds.remove(messageId);

  /// 是否已钉住。
  bool isPinned(String messageId) => _pinnedIds.contains(messageId);

  /// 懒加载检索锚点（全量历史），用于 RAG 检索候选。
  ///
  /// 首次调用从 [AssistantSessionRepo] 读回全量；之后复用内存副本，新增消息经
  /// [append]/[appendAll] 已同步，避免重复读 DB。
  Future<List<AssistantSessionMessage>> loadRetrievalAnchor() async {
    if (!_anchorLoaded) {
      _anchor = await _repo.loadMessages(sessionId);
      _anchorLoaded = true;
      // 重建最近窗口（以 DB 为准，覆盖可能的重建前内存状态）。
      _recent
        ..clear()
        ..addAll(_recentFromAnchor());
      _trimRecent();
    }
    return List.unmodifiable(_anchor);
  }

  /// 取钉住消息的完整内容（从锚点/窗口解析，内容始终来自 DB 源）。
  List<AssistantSessionMessage> resolvePinned() {
    final byId = <String, AssistantSessionMessage>{};
    for (final m in _anchor) {
      byId[m.id] = m;
    }
    for (final m in _recent) {
      byId[m.id] = m;
    }
    final result = <AssistantSessionMessage>[];
    for (final id in _pinnedIds) {
      final m = byId[id];
      if (m != null) result.add(m);
    }
    // 按时间升序，保证 LLM 上下文顺序稳定。
    result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }

  /// 清空运行时窗口（切 session / 退出时调用；不删 DB）。
  void clearRuntime() {
    _recent.clear();
    _pinnedIds.clear();
    _anchor.clear();
    _anchorLoaded = false;
  }

  /// 用全量列表重建 [_recent]（纯内存操作，不触 DB）。
  ///
  /// 用于 `_loadSession` 后将 DB 加载的全量历史同步到内存窗口，
  /// 修复首次推理丢失历史上下文的问题（D-07 / PRD 7.5d item 1）。
  ///
  /// 若锚点已懒加载（[_anchorLoaded]），同步重建 [_anchor]，保持三源一致。
  void rebuildFrom(List<AssistantSessionMessage> all) {
    _recent
      ..clear()
      ..addAll(all);
    _trimRecent();
    if (_anchorLoaded) {
      _anchor
        ..clear()
        ..addAll(all);
    }
  }

  /// 按条件从 [_recent] 移除条目（纯内存操作，不触 DB）。
  ///
  /// 用于 `deleteMessage` 后同步移除已删消息，保证 _recent 与 _messages/DB
  /// 一致（D-07 / PRD 7.5d item 3）。DB 删除由调用方（Notifier）经 Repo 完成。
  ///
  /// 若锚点已懒加载（[_anchorLoaded]），同步移除 [_anchor] 中满足条件的条目。
  void removeWhere(bool Function(AssistantSessionMessage) test) {
    _recent.removeWhere(test);
    if (_anchorLoaded) _anchor.removeWhere(test);
  }

  /// 从 [_recent] 尾部移除最多 [count] 条（纯内存操作，不触 DB）。
  ///
  /// 用于 `regenerate.onApproved` 后同步移除尾部 assistant 消息，
  /// 保证 _recent 与 _messages 一致（D-07 / PRD 7.5d item 3）。
  /// DB 删除由调用方（Notifier）经 Repo 完成。
  ///
  /// 若锚点已懒加载（[_anchorLoaded]），同步移除 [_anchor] 尾部对应数量。
  /// [count] 超出实际长度时 clamp 到实际长度，不抛异常。
  void removeLast(int count) {
    final actual = count.clamp(0, _recent.length);
    if (actual > 0) {
      _recent.removeRange(_recent.length - actual, _recent.length);
    }
    if (_anchorLoaded) {
      final anchorActual = count.clamp(0, _anchor.length);
      if (anchorActual > 0) {
        _anchor.removeRange(_anchor.length - anchorActual, _anchor.length);
      }
    }
  }

  List<AssistantSessionMessage> _recentFromAnchor() {
    final sorted = [..._anchor]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return sorted;
  }

  void _trimRecent() {
    while (_recent.length > recentWindowSize) {
      _recent.removeAt(0);
    }
  }
}
