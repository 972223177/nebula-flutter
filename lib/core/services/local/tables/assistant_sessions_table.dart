import 'package:drift/drift.dart';

/// AI 助手会话表 — Drift 表定义
///
/// 字段对齐 [AssistantSession]
/// (lib/features/ai_assistant/data/models/assistant_session_model.dart)
/// 主键 id（UUID v4）
///
/// ## 用户级隔离
///
/// `userId` 列把每个会话绑定到其所属账号，避免账号切换时会话串扰/隐私泄露。
/// 与 `conversations` / `ai_assistant_messages` 表的 `user_id` 隔离模式保持一致。
/// 所有 DAO 读写都必须带 `userId` 条件（见 [AssistantSessionsDao]）。
@DataClassName('AssistantSessionRow')
class AssistantSessions extends Table {
  @override
  String get tableName => 'assistant_sessions';

  @override
  Set<Column> get primaryKey => {id};

  TextColumn get id => text().withLength(min: 1, max: 64)();
  // 用户级隔离键：绑定会话所属账号。
  TextColumn get userId => text().withLength(min: 1, max: 32)();
  // 关联 persona（assistant_personas.id），空字符串表示默认助手。
  TextColumn get personaId => text().withLength(min: 0, max: 64)();
  TextColumn get title => text().withLength(min: 0, max: 256)();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
}
