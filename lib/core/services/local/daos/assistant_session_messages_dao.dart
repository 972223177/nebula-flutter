import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/assistant_session_messages_table.dart';

part 'assistant_session_messages_dao.g.dart';

/// AI 助手会话消息 DAO — SSOT 写库入口（持久化落盘）。
///
/// ## 与 T8 InSessionMemoryStore 的分工
///
/// 本 DAO 是**唯一持久化写路径**；[InSessionMemoryStore]（T8）不直接写 DB。
/// 所有消息（含 T8 压缩摘要）经 [AssistantSessionRepo] 注入 `userId` 后落本表。
///
/// 所有读写都带 [userId] + [sessionId]，[deleteAll] 必须传 [userId] + [sessionId]。
@DriftAccessor(tables: [AssistantSessionMessages])
class AssistantSessionMessagesDao extends DatabaseAccessor<AppDatabase>
    with _$AssistantSessionMessagesDaoMixin {
  AssistantSessionMessagesDao(super.db);

  Future<void> upsert(AssistantSessionMessageRow row) =>
      into(assistantSessionMessages).insertOnConflictUpdate(row);

  Future<void> upsertBatch(List<AssistantSessionMessageRow> rows) {
    if (rows.isEmpty) return Future.value();
    return batch((b) {
      b.insertAll(
        assistantSessionMessages,
        rows,
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  Future<int> deleteById(String userId, String id) =>
      (delete(assistantSessionMessages)
            ..where((t) => t.userId.equals(userId))
            ..where((t) => t.id.equals(id)))
          .go();

  /// 清空某个会话的全部消息（**必须传 [userId] + [sessionId]**）。
  Future<int> deleteAll(String userId, String sessionId) =>
      (delete(assistantSessionMessages)
            ..where((t) => t.userId.equals(userId))
            ..where((t) => t.sessionId.equals(sessionId)))
          .go();

  Future<List<AssistantSessionMessageRow>> getAll(String userId, String sessionId) =>
      (select(assistantSessionMessages)
            ..where((t) => t.userId.equals(userId))
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();

  Stream<List<AssistantSessionMessageRow>> watchAll(
    String userId,
    String sessionId,
  ) =>
      (select(assistantSessionMessages)
            ..where((t) => t.userId.equals(userId))
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .watch();
}
