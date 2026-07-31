import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/ai_assistant_messages_table.dart';

part 'ai_assistant_messages_dao.g.dart';

/// AI 助手消息 DAO — 解决 review 报告 H1（SP 全量序列化热点）
///
/// 与 SharedPreferences 全量序列化对比：
/// - 每次 append 单条 INSERT，无全表 decode/encode
/// - Stream 自动推 UI，无需手动 loadAll
/// - 跨进程数据完整保留（用户卸载再安装如果没清数据也能恢复）
///
/// ## 用户级隔离（v10）
///
/// 所有读写方法都带 [userId] 参数，WHERE 必带 `user_id = userId`，保证不同账号的
/// AI 助手消息互不串扰、不被其他账号读取（隐私泄露）。[deleteAll] 必须传 [userId]
/// 按账号清空，**不存在无 userId 的全表清空**。
@DriftAccessor(tables: [AiAssistantMessages])
class AiAssistantMessagesDao extends DatabaseAccessor<AppDatabase>
    with _$AiAssistantMessagesDaoMixin {
  AiAssistantMessagesDao(super.db);

  /// 单条 upsert（按主键冲突则替换）。
  ///
  /// [row] 必须已携带 `userId`（由 Repository 注入），否则会破坏用户级隔离。
  Future<void> upsert(AiAssistantMessageRow row) =>
      into(aiAssistantMessages).insertOnConflictUpdate(row);

  /// 批量 upsert（事务内一次性 insertAll，比循环单条快约 10x）。
  ///
  /// [rows] 中每条都必须已携带 `userId`。
  Future<void> upsertBatch(List<AiAssistantMessageRow> rows) {
    if (rows.isEmpty) return Future.value();
    return batch((b) {
      b.insertAll(
        aiAssistantMessages,
        rows,
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// 按 id 精确删除（限定 [userId]，防止误删其他账号消息）。
  Future<int> deleteById(String userId, String id) => (delete(aiAssistantMessages)
        ..where((t) => t.userId.equals(userId))
        ..where((t) => t.id.equals(id)))
      .go();

  /// 按账号清空（**必须传 [userId]**，禁止无条件的全表清空以防误删他人数据）。
  Future<int> deleteAll(String userId) =>
      (delete(aiAssistantMessages)..where((t) => t.userId.equals(userId))).go();

  /// 一次性读取某账号全部消息（按 createdAt 升序）。
  Future<List<AiAssistantMessageRow>> getAll(String userId) =>
      (select(aiAssistantMessages)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();

  /// 读取某账号全部 id 列表（按 createdAt 升序），用于 FIFO 淘汰检查。
  ///
  /// 只取 id 字符串（每条 ~32 字节），500 条 ≈ 16KB，瞬时。
  /// 比 `getAll()` 后取 first.id 更省 IO（不必读 content 等字段）。
  /// 限定 [userId]，FIFO 淘汰不会误删其他账号消息。
  Future<List<String>> getIdsAsc(String userId) =>
      (select(aiAssistantMessages)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .map((row) => row.id)
          .get();

  /// 订阅某账号全部消息列表（按 createdAt 升序）。
  ///
  /// 调用方应通过 `ref.read` 拿到值或订阅 Stream；
  /// AI 助手的 Repository 会把 Stream 推入内存 cache + 同步推 UI。
  Stream<List<AiAssistantMessageRow>> watchAll(String userId) =>
      (select(aiAssistantMessages)
            ..where((t) => t.userId.equals(userId))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .watch();
}
