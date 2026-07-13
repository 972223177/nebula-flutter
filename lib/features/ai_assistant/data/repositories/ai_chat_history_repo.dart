import 'dart:async';

import 'package:nebula_flutter/core/services/local/daos/ai_assistant_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';

import '../models/ai_message.dart';

/// AI 助手聊天历史 Repository（Drift 持久化）。
///
/// ## 设计：Drift 持久化 + 同步 cache
///
/// review 报告 H1 的 IO 热点（每次 sendMessage 都全表 decode/encode）通过
/// 将消息迁到 [AiAssistantMessagesDao]（Drift row-level IO）解决。
///
/// ### cache 与 DB 一致性
///
/// in-memory cache 与 Drift DB 保持同步。**写操作（append / saveAll）同步
/// 更新 cache**，read 操作（loadAll）从 cache 读取 — 这避免了 "append 后立刻
/// loadAll 拿到旧 cache" 的 race：
///
/// - [append] 立即把消息放入 cache，再写 DB（Stream emit 异步冗余验证）
/// - [saveAll] 立即用 trimmed 更新 cache，再清表 + 重写 DB
/// - [loadAll] 直接返回 cache 浅拷贝（cache 空时同步从 DB 回填）
///
/// ### Stream 推送（异步冗余）
///
/// [AiAssistantMessagesDao.watchAll] 持续把 DB 变化推入 cache。即使写入路径
/// 出现 cache 临时不一致，Stream 也会在 DB 完成时纠正。这是 belt-and-suspenders
/// 设计：写路径同步 update + Stream 异步校对。
///
/// ### dispose 时的 cleanup
///
/// [_disposed] flag 用于忽略 dispose 后到达的 Stream 事件（不应该再覆盖 cache）。
/// [_watchSub] 取消订阅避免内存泄漏。
class AiChatHistoryRepo {
  static const int kMaxMessages = 500;

  final AiAssistantMessagesDao _dao;

  /// 内存 cache，与 Drift DB 保持同步。
  final List<AiMessage> _cache = [];

  StreamSubscription<List<AiAssistantMessageRow>>? _watchSub;
  bool _disposed = false;

  AiChatHistoryRepo(this._dao) {
    _watchSub = _dao.watchAll().listen((rows) {
      if (_disposed) return;
      _cache
        ..clear()
        ..addAll(rows.map(_rowToModel));
    });
  }

  /// 当前是否已被 dispose。
  bool get isDisposed => _disposed;

  /// 读取全部消息（返回浅拷贝）。
  ///
  /// 在 cache 未填充时（首次加载），同步走 [AiAssistantMessagesDao.getAll]
  /// 一次回填。其他时间直接返回 cache 浅拷贝。
  Future<List<AiMessage>> loadAll() async {
    if (_cache.isEmpty) {
      final rows = await _dao.getAll();
      _cache
        ..clear()
        ..addAll(rows.map(_rowToModel));
    }
    return List.unmodifiable(_cache);
  }

  /// 追加一条消息，超出上限时淘汰最早一条（FIFO）。
  ///
  /// **cache 同步更新**：`append` 后立即可读，无需等 Stream。
  /// 即使后续 DB 操作失败，cache 已包含消息（write-best-effort）。
  Future<void> append(AiMessage message) async {
    if (_disposed) return;
    // FIFO：先淘汰 cache 中最旧条目与 DB 中对应行
    String? evictedId;
    if (_cache.length >= kMaxMessages) {
      evictedId = _cache.first.id;
      _cache.removeAt(0);
    }
    // 同步更新 cache（保证 append 后立刻 loadAll 看到新消息）
    _cache.add(message);
    // DB 写入（异步，可能失败但不回滚 cache — 与原始 SP 行为一致）
    if (evictedId != null) {
      await _dao.deleteById(evictedId);
    }
    await _dao.upsert(_modelToRow(message));
  }

  /// 全量覆写（事务内批量 upsert）。
  ///
  /// **cache 同步更新**：`saveAll` 后立即可读。
  Future<void> saveAll(List<AiMessage> messages) async {
    if (_disposed) return;
    final trimmed = messages.length > kMaxMessages
        ? messages.sublist(messages.length - kMaxMessages)
        : messages;
    // 同步更新 cache
    _cache
      ..clear()
      ..addAll(trimmed);
    // DB 写入
    await _dao.deleteAll();
    if (trimmed.isNotEmpty) {
      await _dao.upsertBatch(trimmed.map(_modelToRow).toList());
    }
  }

  /// 清空全部。
  Future<void> clear() async {
    if (_disposed) return;
    _cache.clear();
    await _dao.deleteAll();
  }

  /// 释放资源：取消 Stream 订阅、清空 cache、标记 disposed。
  void dispose() {
    _disposed = true;
    _watchSub?.cancel();
    _watchSub = null;
    _cache.clear();
  }

  // ── 模型 ↔ Row 转换 ──

  static AiMessage _rowToModel(AiAssistantMessageRow row) {
    return AiMessage(
      id: row.id,
      role: AiMessageRole.values.firstWhere(
        (r) => r.name == row.role,
        orElse: () => AiMessageRole.user,
      ),
      content: row.content,
      createdAt: row.createdAt,
      tokenCount: row.tokenCount,
    );
  }

  static AiAssistantMessageRow _modelToRow(AiMessage msg) {
    return AiAssistantMessageRow(
      id: msg.id,
      role: msg.role.name,
      content: msg.content,
      createdAt: msg.createdAt,
      tokenCount: msg.tokenCount,
    );
  }
}
