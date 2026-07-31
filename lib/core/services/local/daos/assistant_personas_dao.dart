import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/assistant_personas_table.dart';

part 'assistant_personas_dao.g.dart';

/// AI 助手人格 DAO — SSOT 写库入口。
///
/// 所有读写都带 [userId]；内置 persona（userId='0'）由初始化写入、调用方只读。
/// 不存在无 userId 的全表清空。
@DriftAccessor(tables: [AssistantPersonas])
class AssistantPersonasDao extends DatabaseAccessor<AppDatabase>
    with _$AssistantPersonasDaoMixin {
  AssistantPersonasDao(super.db);

  Future<void> upsert(AssistantPersonaRow row) =>
      into(assistantPersonas).insertOnConflictUpdate(row);

  Future<int> deleteById(String userId, String id) =>
      (delete(assistantPersonas)
            ..where((t) => t.userId.equals(userId))
            ..where((t) => t.id.equals(id)))
          .go();

  /// 按账号清空（**必须传 [userId]**）。
  Future<int> deleteAll(String userId) =>
      (delete(assistantPersonas)..where((t) => t.userId.equals(userId))).go();

  Future<List<AssistantPersonaRow>> getAll(String userId) =>
      (select(assistantPersonas)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
          .get();

  Stream<List<AssistantPersonaRow>> watchAll(String userId) =>
      (select(assistantPersonas)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
          .watch();
}
