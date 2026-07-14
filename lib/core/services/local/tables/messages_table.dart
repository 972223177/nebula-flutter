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
  TextColumn get messageType =>
      text().withLength(min: 1, max: 16).withDefault(const Constant('TEXT'))();
  IntColumn get status => integer()
      .map(const MessageStatusConverter())
      .withDefault(const Constant(0))();
  IntColumn get clientTs => integer()();
  IntColumn get serverTs => integer().nullable()();
  IntColumn get receiverUid => integer().nullable()();
  IntColumn get seq => integer().nullable()();
}
