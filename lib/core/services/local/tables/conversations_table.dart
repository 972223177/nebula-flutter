import 'package:drift/drift.dart';

import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

/// 会话列表 — Drift 表定义
///
/// 字段对齐 [ConversationModel](lib/features/conversation/data/models/conversation_model.dart)
/// 主键 conversation_id,user_id 支持多用户隔离(原 Hive 靠 Box 名)
@DataClassName('Conversation')
@TableIndex(name: 'idx_conv_user_updated', columns: {#userId, #lastUpdatedAt})
class Conversations extends Table {
  @override
  String get tableName => 'conversations';

  @override
  Set<Column> get primaryKey => {conversationId};

  TextColumn get conversationId => text().withLength(min: 1, max: 128)();
  TextColumn get userId => text().withLength(min: 1, max: 32)();
  IntColumn get type =>
      /// 会话类型,存 [ConversationType] 枚举整型值
      /// (PRIVATE=1/GROUP=2,UNKNOWN=0 为哑值),与 proto/SQL DDL 一致。
      integer().withDefault(Constant(ConversationType.PRIVATE.value))();
  TextColumn get name => text().withLength(max: 64).nullable()();
  TextColumn get avatarUrl => text().withLength(max: 512).nullable()();
  TextColumn get lastMessagePreview => text().withLength(max: 256).nullable()();
  IntColumn get lastMessageTs => integer().nullable()();
  IntColumn get lastUpdatedAt => integer()();
  IntColumn get unreadCount => integer().withDefault(const Constant(0))();
  IntColumn get lastReadMsgId => integer().nullable()();
}
