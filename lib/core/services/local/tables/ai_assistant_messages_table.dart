import 'package:drift/drift.dart';

/// AI 助手消息表 — Drift 表定义
///
/// 主键 id（UUID v4）
///
/// ## 用户级隔离（v10）
///
/// `userId` 列把每条 AI 助手消息绑定到其产生账号，避免账号切换时历史串扰/隐私泄露。
/// 与 `conversations` 表（v8 起）的 `user_id` 隔离模式保持一致。
/// 所有 DAO 读写都必须带 `userId` 条件（见 [AiAssistantMessagesDao]）。
///
/// ## v12 兼容保留
///
/// 新架构消息落 `assistant_session_messages`（带 sessionId 维度）；
/// 本表保留作为 v12 历史搬迁的安全回退源（见 [AppDatabase.migrateAiAssistantHistory]）。
@DataClassName('AiAssistantMessageRow')
class AiAssistantMessages extends Table {
  @override
  String get tableName => 'ai_assistant_messages';

  @override
  Set<Column> get primaryKey => {id};

  TextColumn get id => text().withLength(min: 1, max: 64)();
  // 用户级隔离键：绑定消息所属账号（来自 TokenManager.getCurrentUserId 的字符串形式）。
  // 历史遗留（升级前）数据在 v10 迁移时回填为当前登录账号。
  TextColumn get userId => text().withLength(min: 1, max: 32)();
  TextColumn get role => text().withLength(min: 1, max: 16)();
  // max 32000 ≈ maxTokens=8192 (~4 chars/token) 的输出，留 1.5x 余量。
  // 防止恶意输入灌爆 SQLite + 与 messages 表（8000）保持同一数量级安全。
  TextColumn get content => text().withLength(max: 32000)();
  IntColumn get createdAt => integer()();
  IntColumn get tokenCount => integer().withDefault(const Constant(0))();
}
