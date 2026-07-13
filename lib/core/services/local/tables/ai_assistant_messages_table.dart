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
  TextColumn get content => text()();
  IntColumn get createdAt => integer()();
  IntColumn get tokenCount => integer().withDefault(const Constant(0))();
}
