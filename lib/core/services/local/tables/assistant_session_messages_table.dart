import 'package:drift/drift.dart';

/// AI 助手会话消息表 — Drift 表定义
///
/// 字段对齐 [AssistantSessionMessage]
/// (lib/features/ai_assistant/data/models/assistant_session_model.dart)
/// 主键 id（UUID v4）
///
/// ## 与 T8 InSessionMemoryStore 的分工（架构约束）
///
/// 本表是**持久化 SSOT**（Drift，跨进程保留）；[InSessionMemoryStore]（T8）
/// 是运行时会话内短期记忆抽象（窗口快照/ReAct 中间态），**不持有写路径**。
/// 所有需要落盘的消息（含 T8 压缩后的摘要消息）统一经
/// [AssistantSessionRepo] 注入 `userId` 后写入本表，禁止在 MemoryStore 内直写 DB。
///
/// ## 用户级隔离
///
/// 同 `assistant_sessions`：所有 DAO 读写都带 `userId` + `sessionId` 条件。
@DataClassName('AssistantSessionMessageRow')
class AssistantSessionMessages extends Table {
  @override
  String get tableName => 'assistant_session_messages';

  @override
  Set<Column> get primaryKey => {id};

  TextColumn get id => text().withLength(min: 1, max: 64)();
  // 用户级隔离键。
  TextColumn get userId => text().withLength(min: 1, max: 32)();
  // 所属会话（assistant_sessions.id）。
  TextColumn get sessionId => text().withLength(min: 1, max: 64)();
  TextColumn get role => text().withLength(min: 1, max: 16)();
  // 与 ai_assistant_messages 一致：上限 32000。
  TextColumn get content => text().withLength(max: 32000)();
  IntColumn get tokenCount => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
}
