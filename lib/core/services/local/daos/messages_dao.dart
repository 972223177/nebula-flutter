import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/messages_table.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';

part 'messages_dao.g.dart';

/// 消息 DAO — Stream watch 是 SSOT 唯一读取入口
///
/// 三件套:watchByConversation / upsert / deleteById
/// 私有 _toModel / _toCompanion 在 DAO 边界做 Drift Row ↔ Domain Model 转换
@DriftAccessor(tables: [Messages])
class MessagesDao extends DatabaseAccessor<AppDatabase>
    with _$MessagesDaoMixin {
  MessagesDao(super.db);

  /// 订阅指定会话的消息列表
  ///
  /// 排序:seq DESC → serverTs DESC → clientTs DESC
  /// 命中 idx_msg_conv_seq 索引
  Stream<List<MessageModel>> watchByConversation(
    String conversationId, {
    required String userId,
  }) {
    final query = select(messages)
      ..where((m) => m.conversationId.equals(conversationId))
      ..orderBy([
        (m) => OrderingTerm.desc(m.seq),
        (m) => OrderingTerm.desc(m.serverTs),
        (m) => OrderingTerm.desc(m.clientTs),
      ]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 写入或更新(PK 冲突覆盖) — 消息状态流转走同 PK 覆盖
  Future<void> upsert(MessageModel model) {
    return into(messages).insertOnConflictUpdate(_toCompanion(model));
  }

  /// 批量 upsert(loadMore 分页同步用,避免 N 次单条 IO)
  Future<void> upsertBatch(List<MessageModel> msgs) {
    return batch((b) {
      b.insertAll(
        messages,
        msgs.map(_toCompanion),
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// 根据 localId 删除(撤回消息)
  Future<int> deleteById(String localId) {
    return (delete(messages)..where((m) => m.localId.equals(localId))).go();
  }

  /// 清空某会话所有消息
  Future<int> deleteByConversation(String conversationId) {
    return (delete(messages)
          ..where((m) => m.conversationId.equals(conversationId)))
        .go();
  }

  /// 根据 localId 查询单条消息(用于 sendMessage 失败时拿到乐观消息引用)
  Future<MessageModel?> findByClientId(String localId) async {
    final row = await (select(messages)..where((m) => m.localId.equals(localId)))
        .getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  /// 查询某会话中指定状态的消息（用于启动时恢复 SENDING 消息）。
  Future<List<MessageModel>> findByConversationAndStatus(
    String conversationId, {
    required MessageStatus status,
  }) async {
    final rows = await (select(messages)
          ..where(
            (m) =>
                m.conversationId.equals(conversationId) &
                m.status.equals(status.index),
          ))
        .get();
    return rows.map(_toModel).toList(growable: false);
  }

  // ── Drift Row ↔ Domain Model 转换 ──

  MessagesCompanion _toCompanion(MessageModel m) {
    return MessagesCompanion(
      localId: Value(m.localId),
      conversationId: Value(m.conversationId),
      msgId: Value(m.msgId),
      senderUid: Value(m.senderUid),
      content: Value(m.content),
      messageType: Value(m.messageType),
      status: Value(m.status), // MessageStatusConverter 自动转换
      clientTs: Value(m.clientTs),
      serverTs: Value(m.serverTs),
      receiverUid: Value(m.receiverUid),
      seq: Value(m.seq),
    );
  }

  MessageModel _toModel(Message data) {
    return MessageModel(
      localId: data.localId,
      msgId: data.msgId,
      conversationId: data.conversationId,
      senderUid: data.senderUid,
      content: data.content,
      messageType: data.messageType,
      status: data.status, // MessageStatusConverter 自动反序列化
      clientTs: data.clientTs,
      serverTs: data.serverTs,
      receiverUid: data.receiverUid,
      seq: data.seq,
    );
  }
}
