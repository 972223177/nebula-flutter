import 'package:drift/drift.dart';

/// AI 助手人格（Persona）表 — Drift 表定义
///
/// 字段对齐 [AssistantPersona]
/// (lib/features/ai_assistant/data/models/assistant_session_model.dart)
/// 主键 id（UUID v4）
///
/// ## 用户级隔离
///
/// `userId` 列把每个 persona 绑定到其创建账号；`isBuiltin=true` 的系统预设
/// persona 由 app 初始化时写入（userId 写 `'0'` 占位，全账号共享只读）。
/// 与 `assistant_sessions` / `assistant_session_messages` 的 `user_id` 隔离模式一致。
@DataClassName('AssistantPersonaRow')
class AssistantPersonas extends Table {
  @override
  String get tableName => 'assistant_personas';

  @override
  Set<Column> get primaryKey => {id};

  TextColumn get id => text().withLength(min: 1, max: 64)();
  // 用户级隔离键；内置 persona 填 '0' 占位（全账号共享只读）。
  TextColumn get userId => text().withLength(min: 1, max: 32)();
  TextColumn get name => text().withLength(min: 1, max: 64)();
  TextColumn get description => text().withLength(min: 0, max: 256)();
  // 系统提示词（人格化核心），上限 8000（≈ 2K token 余量）。
  TextColumn get systemPrompt => text().withLength(max: 8000)();
  // 头像 emoji（用户级 Persona 仅 features/ai_assistant 可见，不泄露其他模块）。
  TextColumn get avatarEmoji => text().withLength(min: 0, max: 8)();
  IntColumn get createdAt => integer()();
  BoolColumn get isBuiltin => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  // 上下文窗口硬上限（token 数），对齐 AssistantPersona.maxTokens。
  // 默认 2048 与 CharacterRole.maxTokens 历史默认值对齐。
  IntColumn get maxTokens => integer().withDefault(const Constant(2048))();
}
