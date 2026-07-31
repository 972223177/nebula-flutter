import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/assistant_sessions_table.dart';

part 'assistant_sessions_dao.g.dart';

/// AI 助手会话 DAO — SSOT 写库入口。
///
/// 所有读写方法都带 [userId] 参数，WHERE 必带 `user_id = userId`，保证不同账号的
/// 会话互不串扰。[deleteAll] / [deleteById] 必须传 [userId]，禁止无条件的全表清空。
@DriftAccessor(tables: [AssistantSessions])
class AssistantSessionsDao extends DatabaseAccessor<AppDatabase>
    with _$AssistantSessionsDaoMixin {
  AssistantSessionsDao(super.db);

  Future<void> upsert(AssistantSessionRow row) =>
      into(assistantSessions).insertOnConflictUpdate(row);

  Future<int> deleteById(String userId, String id) =>
      (delete(assistantSessions)
            ..where((t) => t.userId.equals(userId))
            ..where((t) => t.id.equals(id)))
          .go();

  /// 按账号清空（**必须传 [userId]**）。
  Future<int> deleteAll(String userId) =>
      (delete(assistantSessions)..where((t) => t.userId.equals(userId))).go();

  Future<List<AssistantSessionRow>> getAll(String userId) =>
      (select(assistantSessions)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .get();

  Stream<List<AssistantSessionRow>> watchAll(String userId) =>
      (select(assistantSessions)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .watch();
}
