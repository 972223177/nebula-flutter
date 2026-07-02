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
  /// 排序:`sortKey DESC` → `localId ASC`
  ///   - `sortKey` = `COALESCE(server_ts, client_ts)`(业务真实时间,贴齐
  ///     [MessageModel.sortKey])
  ///   - 避开 nullable 的 `seq` 作为主排序键:乐观消息 `seq=NULL`,若用 `seq DESC`
  ///     会被排到 SQL 结果集末尾,服务端回写 seq 后再 upsert 会"跳位"。
  ///   - 改用 `sortKey`(业务时间)+ `localId ASC` 兜底稳定排序,保证乐观消息
  ///     始终在最新位置,seq 回写后位置不变。
  /// 命中 `idx_msg_conv_seq` (conversationId, seq) 索引的 conversationId 前缀。
  Stream<List<MessageModel>> watchByConversation(
    String conversationId, {
    required String userId,
  }) {
    final query = select(messages)
      ..where((m) => m.conversationId.equals(conversationId))
      ..orderBy([
        // 业务时间倒序(serverTs 优先,缺失时退化到 clientTs)。
        // CustomExpression 直写 SQL,等价于 COALESCE(server_ts, client_ts) DESC。
        // 避坑:drift 的 `coalesce` 顶层函数要求 `T extends Object`,而
        // serverTs/clientTs 是 `IntColumn`(可空),类型不匹配;`customExpression`
        // 是类不是函数。改用 CustomExpression 直接拼列名(SQL 标识符
        // 都是 Drift 内部名,跨方言无差异)。
        (m) => OrderingTerm(
              expression: const CustomExpression<int>(
                'COALESCE(server_ts, client_ts)',
              ),
              mode: OrderingMode.desc,
            ),
        (m) => OrderingTerm.asc(m.localId), // 同 ms 内稳定排序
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

  /// 查指定会话的本地最大 msgId(忽略乐观消息 msgId=NULL)。
  ///
  /// 用于断连补偿起点计算:从 lastSeenMsgId+1 开始 forward 拉取,避免重复拉已
  /// 持有的消息。表为空 / 全是乐观消息(msgId=NULL)时返回 0。
  ///
  /// 注:这里用 `msgId` 而非 `seq`,因为 `seq` 字段只在 SendMessageResp 中
  /// 返回(自己发出去的消息),`ChatMessage`(收到的消息)不带 seq。
  /// `msgId` 是每条消息的全局唯一 ID,服务端可用于增量拉取的 cursor。
  Future<int> getMaxMsgId(String conversationId) async {
    final maxExpr = messages.msgId.max();
    final query = selectOnly(messages)
      ..addColumns([maxExpr])
      ..where(messages.conversationId.equals(conversationId));
    final row = await query.getSingleOrNull();
    return row?.read(maxExpr) ?? 0;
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
