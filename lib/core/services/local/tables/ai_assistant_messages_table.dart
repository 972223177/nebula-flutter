import 'package:drift/drift.dart';

/// AI 助手消息表 — Drift 表定义
///
/// 字段对齐 [AiMessage]
/// (lib/features/ai_assistant/data/models/ai_message.dart)
/// 主键 id（UUID v4）
@DataClassName('AiAssistantMessageRow')
class AiAssistantMessages extends Table {
  @override
  String get tableName => 'ai_assistant_messages';

  @override
  Set<Column> get primaryKey => {id};

  TextColumn get id => text().withLength(min: 1, max: 64)();
  TextColumn get role => text().withLength(min: 1, max: 16)();
  // max 32000 ≈ maxTokens=8192 (~4 chars/token) 的输出，留 1.5x 余量。
  // 防止恶意输入灌爆 SQLite + 与 messages 表（8000）保持同一数量级安全。
  TextColumn get content => text().withLength(max: 32000)();
  IntColumn get createdAt => integer()();
  IntColumn get tokenCount => integer().withDefault(const Constant(0))();
}
