part of 'database.dart';

/// FTS5 全文搜索基础设施(Phase 6 G 任务)。
///
/// **设计动机**:
/// - 消息搜索是 IM 基础需求(找聊天记录),LIKE 模糊匹配性能差
///   (全表扫描 + 字段无法利用索引)
/// - FTS5 是 SQLite 内置的全文搜索引擎,支持分词/高亮/排序/前缀
/// - 代价:需要单独建 virtual table + 3 触发器同步 content
///
/// **影子表设计**:
/// - `messages_fts(content, conversation_id, sender_uid)` — FTS5 virtual table
/// - 3 触发器(ai/ad/au)在 messages INSERT/UPDATE/DELETE 时同步 FTS 影子表
/// - 使用 [external content] 选项把存储委托给 messages 表(节省空间)
///
/// **回填**:
/// - v3 升级时,已有 messages 行不在 FTS 影子表中 → [backfill] 用
///   `INSERT INTO messages_fts(messages_fts, rowid) SELECT localId, ...`
///   一键全量灌入
///
/// **搜索 API**:见 [MessagesDao.searchByContent]
class Fts5Setup {
  /// 创建 messages_fts 影子表 + 3 触发器。
  ///
  /// 幂等:重复执行会因 "table already exists" / "trigger already exists"
  /// 抛异常,调用方需保证 schemaVersion 正确(只在 onCreate / onUpgrade 调)。
  static Future<void> create(AppDatabase db) async {
    // 1. FTS5 影子表 — content='messages' 表示存储在原 messages 表
    //    (节省磁盘,避免双份数据)
    await db.customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(
        content,
        conversation_id UNINDEXED,
        sender_uid UNINDEXED,
        content='messages',
        content_rowid='rowid',
        tokenize='unicode61 remove_diacritics 2'
      )
    ''');

    // 2. AFTER INSERT 触发器 — 新消息入库时同步 FTS
    await db.customStatement('''
      CREATE TRIGGER IF NOT EXISTS messages_ai AFTER INSERT ON messages BEGIN
        INSERT INTO messages_fts(rowid, content, conversation_id, sender_uid)
        VALUES (new.rowid, new.content, new.conversation_id, new.sender_uid);
      END
    ''');

    // 3. AFTER DELETE 触发器 — 撤回/删除消息时同步 FTS
    await db.customStatement('''
      CREATE TRIGGER IF NOT EXISTS messages_ad AFTER DELETE ON messages BEGIN
        INSERT INTO messages_fts(messages_fts, rowid, content, conversation_id, sender_uid)
        VALUES ('delete', old.rowid, old.content, old.conversation_id, old.sender_uid);
      END
    ''');

    // 4. AFTER UPDATE 触发器 — 编辑消息时同步 FTS(content 改了)
    await db.customStatement('''
      CREATE TRIGGER IF NOT EXISTS messages_au AFTER UPDATE ON messages BEGIN
        INSERT INTO messages_fts(messages_fts, rowid, content, conversation_id, sender_uid)
        VALUES ('delete', old.rowid, old.content, old.conversation_id, old.sender_uid);
        INSERT INTO messages_fts(rowid, content, conversation_id, sender_uid)
        VALUES (new.rowid, new.content, new.conversation_id, new.sender_uid);
      END
    ''');
  }

  /// 回填已有 messages 到 FTS 影子表。
  ///
  /// 仅在 v2 → v3 升级时调用;新建库(onCreate)不需要 — 触发器会自动同步。
  /// `INSERT INTO messages_fts(messages_fts) SELECT ...` 是 FTS5 的"重建"语义,
  /// 会用 SELECT 结果**全量替换**影子表内容,确保与 messages 一致。
  static Future<void> backfill(AppDatabase db) async {
    await db.customStatement('''
      INSERT INTO messages_fts(messages_fts, rowid, content, conversation_id, sender_uid)
      SELECT 'rebuild', rowid, content, conversation_id, sender_uid
      FROM messages
    ''');
  }
}
