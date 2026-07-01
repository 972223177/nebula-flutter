import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/conversations_table.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';

part 'conversations_dao.g.dart';

/// 会话 DAO — Stream watch 是 SSOT 唯一读取入口
///
/// 三件套:watchAll / upsert / deleteById
/// 私有 _toModel / _toCompanion 在 DAO 边界做 Drift Row ↔ Domain Model 转换
@DriftAccessor(tables: [Conversations])
class ConversationsDao extends DatabaseAccessor<AppDatabase>
    with _$ConversationsDaoMixin {
  ConversationsDao(super.db);

  /// 订阅指定用户的会话列表(按 lastUpdatedAt DESC)
  ///
  /// 命中 idx_conv_user_updated 索引
  Stream<List<ConversationModel>> watchAll(String userId) {
    final query = select(conversations)
      ..where((c) => c.userId.equals(userId))
      ..orderBy([(c) => OrderingTerm.desc(c.lastUpdatedAt)]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 写入或更新(PK 冲突覆盖)
  Future<void> upsert(ConversationModel model) {
    return into(conversations).insertOnConflictUpdate(_toCompanion(model));
  }

  /// 订阅用户的群组会话列表（type='group'）。
  Stream<List<ConversationModel>> watchGroups(String userId) {
    final query = select(conversations)
      ..where((c) => c.userId.equals(userId) & c.type.equals('group'))
      ..orderBy([(c) => OrderingTerm.desc(c.lastUpdatedAt)]);
    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 删除指定 conversationId
  Future<int> deleteById(String conversationId) {
    return (delete(conversations)
          ..where((c) => c.conversationId.equals(conversationId)))
        .go();
  }

  /// 将指定会话的未读数清零。
  Future<void> markRead(String conversationId) {
    return (update(conversations)
          ..where((c) => c.conversationId.equals(conversationId)))
        .write(const ConversationsCompanion(unreadCount: Value(0)));
  }

  // ── Drift Row ↔ Domain Model 转换 ──

  ConversationsCompanion _toCompanion(ConversationModel m) {
    return ConversationsCompanion(
      conversationId: Value(m.conversationId),
      userId: Value(m.userId.toString()),
      type: Value(m.type),
      name: Value(m.name),
      avatarUrl: Value(m.avatarUrl),
      lastMessagePreview: Value(m.lastMessagePreview),
      lastMessageTs: Value(m.lastMessageTs),
      lastUpdatedAt: Value(m.lastUpdatedAt),
      unreadCount: Value(m.unreadCount),
      lastReadMsgId: Value(m.lastReadMsgId),
    );
  }

  ConversationModel _toModel(Conversation data) {
    return ConversationModel(
      conversationId: data.conversationId,
      userId: int.parse(data.userId),
      type: data.type,
      name: data.name,
      avatarUrl: data.avatarUrl,
      lastMessagePreview: data.lastMessagePreview,
      lastMessageTs: data.lastMessageTs,
      lastMessageSenderUid: null, // conversations 表未存此字段,DAO 边界丢弃
      lastUpdatedAt: data.lastUpdatedAt,
      unreadCount: data.unreadCount,
      lastReadMsgId: data.lastReadMsgId,
    );
  }
}
