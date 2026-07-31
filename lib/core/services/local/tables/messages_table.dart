import 'package:drift/drift.dart';

import 'package:nebula_flutter/features/chat/data/models/message_model.dart';

/// 消息表 — Drift 表定义
///
/// 字段对齐 [MessageModel](lib/features/chat/data/models/message_model.dart)
/// 主键 local_id(UUID v4,本地稳定,发送前生成)
/// status 用 [MessageStatusConverter] 映射 MessageStatus enum ↔ int
@DataClassName('Message')
@TableIndex(name: 'idx_msg_conv_seq', columns: {#conversationId, #seq})
class Messages extends Table {
  @override
  String get tableName => 'messages';

  @override
  Set<Column> get primaryKey => {localId};

  TextColumn get localId => text().withLength(min: 1, max: 128)();
  TextColumn get conversationId => text().withLength(min: 1, max: 128)();
  IntColumn get msgId => integer().nullable()();
  IntColumn get senderUid => integer()();
  TextColumn get content => text().withLength(min: 1, max: 8000)();
  /// 消息类型:`ChatContentType` 枚举(TEXT/TEXT_AND_IMAGE),存储枚举 `.value`
  /// 默认值 0=ChatContentType.TEXT(写入由 DAO 显式提供,此处仅兜底)
  IntColumn get messageType =>
      integer().withDefault(const Constant(0))();
  IntColumn get status => integer()
      .map(const MessageStatusConverter())
      .withDefault(const Constant(0))();
  IntColumn get clientTs => integer()();
  IntColumn get serverTs => integer().nullable()();
  IntColumn get receiverUid => integer().nullable()();
  IntColumn get seq => integer().nullable()();
}
