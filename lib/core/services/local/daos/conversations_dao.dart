import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/conversations_table.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

part 'conversations_dao.g.dart';

/// 会话 DAO — Stream watch 是 SSOT 唯一读取入口
///
/// 三件套:watchAll / upsert / deleteById
/// 私有 _toModel / _toCompanion 在 DAO 边界做 Drift Row ↔ Domain Model 转换
@DriftAccessor(tables: [Conversations])
class ConversationsDao extends DatabaseAccessor<AppDatabase>
    with _$ConversationsDaoMixin {
  ConversationsDao(super.db);

  /// 订阅指定用户的会话列表(按 lastUpdatedAt DESC)。
  ///
  /// 排序由 SQL 保证:lastUpdatedAt DESC 即"最近活跃优先",
  /// 未读会话因新消息到达同时 bump lastUpdatedAt,天然排在前面。
  /// 命中 idx_conv_user_updated 索引。
  Stream<List<ConversationModel>> watchAll(String userId) {
    final query = select(conversations)
      ..where((c) => c.userId.equals(userId))
      ..orderBy([(c) => OrderingTerm.desc(c.lastUpdatedAt)]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 写入或更新(PK 冲突覆盖)
  ///
  /// [preserveUnreadCount] 默认 false:会写入 model.unreadCount(覆盖数据库原值)。
  /// push 路径设 true:用 `updateMetadata` 等价语义,只更新元数据不覆盖 unreadCount。
  /// (必须用 updateMetadata 才能保留 unreadCount,因为 Drift 的 `insertOnConflictUpdate`
  /// 走 INSERT OR REPLACE 语义,所有字段都会被覆盖。)
  ///
  /// **实现说明**:Drift 的 `insertOnConflictUpdate` + `Companion` 的字段语义是
  /// "Value(x) 写入 / Value.absent() 保留原值",而我们用 `Value(m.unreadCount)`
  /// 总是写入。设 true 时改走 [updateMetadata] 原子 UPDATE 路径,既避免覆盖
  /// unreadCount,又比 read-modify-write 安全。
  Future<void> upsert(ConversationModel model, {bool preserveUnreadCount = false}) {
    if (preserveUnreadCount) {
      // 仅更新元数据,不读 unreadCount,完全不影响未读计数。
      // 若会话不存在(无 row),updateMetadata 影响 0 行 → 后续 incrementUnread
      // 也 no-op,需要兜底"会话创建"在调用方处理。
      return updateMetadata(
        conversationId: model.conversationId,
        lastMessagePreview: model.lastMessagePreview,
        lastMessageTs: model.lastMessageTs ?? 0,
        lastUpdatedAt: model.lastUpdatedAt,
        name: model.name,
      ).then((_) {});
    }
    return into(conversations).insertOnConflictUpdate(_toCompanion(model));
  }

 /// 订阅用户的群组会话列表（type=ConversationType.GROUP）。
  Stream<List<ConversationModel>> watchGroups(String userId) {
    final query = select(conversations)
      ..where((c) => c.userId.equals(userId) & c.type.equals(ConversationType.GROUP.value))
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

  /// 按 conversationId 查询单条会话（测试与补偿场景用）。
  ///
  /// 普通业务路径应使用 [watchAll] 订阅,本方法仅供一次性读取(如测试、
  /// 重连补偿后立即取最新未读数)。返回 null 表示该 conversationId 不存在。
  Future<ConversationModel?> findById(String conversationId) async {
    final row = await (select(conversations)
          ..where((c) => c.conversationId.equals(conversationId))
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  // ── 未读数操作（原子 SQL，避免 read-modify-write 竞态）──

  Future<void> markRead(String conversationId) {
    return (update(conversations)
          ..where((c) => c.conversationId.equals(conversationId)))
        .write(const ConversationsCompanion(unreadCount: Value(0)));
  }

  Future<int> incrementUnread(
    String conversationId, {
    int delta = 1,
  }) {
    final now = serverClock.nowMs();
    return customUpdate(
      'UPDATE conversations '
      'SET unread_count = unread_count + ?1, last_updated_at = ?2 '
      'WHERE conversation_id = ?3',
      variables: [
        Variable.withInt(delta),
        Variable.withInt(now),
        Variable.withString(conversationId),
      ],
      updates: {conversations},
    );
  }

  Future<int> resetUnread(String conversationId) {
    return customUpdate(
      'UPDATE conversations SET unread_count = 0 '
      'WHERE conversation_id = ?',
      variables: [Variable.withString(conversationId)],
      updates: {conversations},
    );
  }

  // ── 元数据增量更新 ──

  /// 写入或更新,但**保留**当前数据库的 unreadCount(用于服务端拉回场景)。
  ///
  /// 使用原子 `UPDATE` 跳过 `unread_count` 字段，消除 read-modify-write 竞态。
  /// 覆盖除 `unreadCount` 以外的所有字段（包括 type/name/lastReadMsgId 等）。
  /// 如果行不存在（首次同步），则用 model 的 unreadCount 全量写入。
  Future<void> upsertPreservingUnread(ConversationModel model) async {
    final affected = await customUpdate(
      'UPDATE conversations SET '
      'user_id = ?1, '
      'type = ?2, '
      'name = ?3, '
      'avatar_url = ?4, '
      'last_message_preview = ?5, '
      'last_message_ts = ?6, '
      'last_updated_at = ?7, '
      'last_read_msg_id = ?8 '
      'WHERE conversation_id = ?9',
      variables: [
        Variable<String>(model.userId.toString()),
        Variable<int>(model.type.value),
        Variable<String>(model.name ?? ''),
        Variable<String>(model.avatarUrl ?? ''),
        Variable<String>(model.lastMessagePreview ?? ''),
        Variable<int>(model.lastMessageTs ?? 0),
        Variable<int>(model.lastUpdatedAt),
        Variable<int>(model.lastReadMsgId ?? 0),
        Variable<String>(model.conversationId),
      ],
      updates: {conversations},
    );
    // 行不存在 → 全量 upsert（首次同步的新会话，unread 初始为 0 没问题）
    if (affected == 0) {
      await upsert(model);
    }
  }

  /// 批量"写入或更新、保留 unreadCount"（启动/刷新/补偿的会话同步路径）。
  ///
  /// 单事务包裹：N 条 UPDATE（+ 行不存在时的 INSERT）合并为 1 次事务提交，
  /// conversations 表级失效从 N 次收敛为 1 次（Drift Stream 在事务提交后才
  /// 通知）——启动期 `conversation/list` 同步不再触发逐条重发风暴。
  /// 行不存在时的兜底语义与单条 [upsertPreservingUnread] 完全一致。
  Future<void> upsertAllPreservingUnread(List<ConversationModel> models) {
    return transaction(() async {
      for (final model in models) {
        await upsertPreservingUnread(model);
      }
    });
  }

  /// 仅更新会话的展示元数据(lastMessagePreview / lastMessageTs /
  /// lastUpdatedAt / name),**不动** unreadCount。
  ///
  /// 关键设计:`upsert` 会用传入的 unreadCount 覆盖数据库原值,而 push
  /// 路径上的"未读"应由 [incrementUnread]/[resetUnread] 原子维护,与
  /// 元数据写入是两条独立链路。混在一起会出现"upsert 写入 0 → 覆盖
  /// 之前 incrementUnread 累加的值"的 bug。
  ///
  /// 若会话不存在,本方法**不会**创建新行(无副作用),调用方应
  /// 在 push 路径中先用 `upsert(model with unreadCount=0)` 创建会话,
  /// 再调本方法更新元数据 —— 但更简单的做法是:首次创建时用普通
  /// [upsert],后续 push 都走本方法。
  Future<int> updateMetadata({
    required String conversationId,
    required String? lastMessagePreview,
    required int lastMessageTs,
    required int lastUpdatedAt,
    String? name,
  }) {
    // name 不为空时:用全字段 UPDATE(覆盖 name);
    // name 为 null 时:排除 name 字段(保留 DB 原值),避免绑定 NULL 类型推断问题。
    if (name != null) {
      return customUpdate(
        'UPDATE conversations SET '
        'last_message_preview = ?1, '
        'last_message_ts = ?2, '
        'last_updated_at = ?3, '
        'name = ?4 '
        'WHERE conversation_id = ?5',
        variables: [
          Variable<String>(lastMessagePreview ?? ''),
          Variable<int>(lastMessageTs),
          Variable<int>(lastUpdatedAt),
          Variable<String>(name),
          Variable<String>(conversationId),
        ],
        updates: {conversations},
      );
    }
    return customUpdate(
      'UPDATE conversations SET '
      'last_message_preview = ?1, '
      'last_message_ts = ?2, '
      'last_updated_at = ?3 '
      'WHERE conversation_id = ?4',
      variables: [
        Variable<String>(lastMessagePreview ?? ''),
        Variable<int>(lastMessageTs),
        Variable<int>(lastUpdatedAt),
        Variable<String>(conversationId),
      ],
      updates: {conversations},
    );
  }

  /// push 消息到达路径专用(缺陷 C-1):**单条**原子 UPSERT 同时完成
  /// "会话创建/元数据写入 + 未读累加"。
  ///
  /// 背景(docs/frame-rate-analysis.md 缺陷 C-1):原 push 路径是
  /// `updateMetadata` + `incrementUnread` 两条独立 UPDATE(新会话是
  /// `upsert(0)` + `incrementUnread`),conversations 表级 watch 会重发
  /// 两次,且两次投影字段不同、`distinctContent` 拦不住。合并为单条
  /// `INSERT ... ON CONFLICT DO UPDATE` 后一次写只重发一次。
  ///
  /// 行为:
  /// - 行不存在:INSERT,`unread_count` 取 [unreadDelta](首个未读);
  /// - 行存在(PK `conversation_id` 冲突):只更新展示元数据 +
  ///   `unread_count = unread_count + delta` 原子累加(并发 push 不丢更新);
  ///   `name` 为 null 时保留 DB 原值(COALESCE);
  /// - [unreadDelta] > 0 时 `last_updated_at` 取 `serverClock.nowMs()`
  ///   (与原 [incrementUnread] 语义一致——未读 bump 让会话以"到达时刻"
  ///   排序),否则用 `model.lastUpdatedAt`(消息 serverTs)。
  ///
  /// [model] 的 `unreadCount` 字段被忽略——未读完全由 [unreadDelta] 接管,
  /// 与"upsert 覆盖 unreadCount"的历史 bug 隔离。
  Future<void> upsertForPush(ConversationModel model, {int unreadDelta = 0}) {
    final updatedAt =
        unreadDelta > 0 ? serverClock.nowMs() : model.lastUpdatedAt;
    return customInsert(
      'INSERT INTO conversations '
      '(conversation_id, user_id, type, name, avatar_url, '
      'last_message_preview, last_message_ts, last_updated_at, '
      'unread_count, last_read_msg_id) '
      'VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10) '
      'ON CONFLICT(conversation_id) DO UPDATE SET '
      'last_message_preview = excluded.last_message_preview, '
      'last_message_ts = excluded.last_message_ts, '
      'last_updated_at = excluded.last_updated_at, '
      'name = COALESCE(excluded.name, conversations.name), '
      'unread_count = conversations.unread_count + ?11',
      variables: [
        Variable.withString(model.conversationId),
        Variable.withString(model.userId.toString()),
        Variable.withInt(model.type.value),
        Variable<String>(model.name),
        Variable<String>(model.avatarUrl),
        Variable<String>(model.lastMessagePreview),
        Variable.withInt(model.lastMessageTs ?? 0),
        Variable.withInt(updatedAt),
        Variable.withInt(unreadDelta),
        Variable.withInt(model.lastReadMsgId ?? 0),
        Variable.withInt(unreadDelta),
      ],
      updates: {conversations},
    );
  }

  /// 更新群组会话的展示元数据(name / avatarUrl / lastUpdatedAt)。
  ///
  /// 专门用于 GROUP_UPDATED push:仅更新群维度的字段,不动 unreadCount、
  /// lastMessagePreview、lastMessageTs 等消息推送路径的元数据,避免干扰。
  /// 若会话不存在(no row),影响 0 行(安全)。
  Future<void> updateGroupMetadata({
    required String conversationId,
    String? name,
    String? avatarUrl,
  }) async {
    final now = serverClock.nowMs();
    final setParts = <String>['last_updated_at = ?1'];
    final vars = <Variable<Object>>[Variable<int>(now)];

    int idx = 2;
    if (name != null && name.isNotEmpty) {
      setParts.add('name = ?$idx');
      vars.add(Variable<String>(name));
      idx++;
    }
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      setParts.add('avatar_url = ?$idx');
      vars.add(Variable<String>(avatarUrl));
      idx++;
    }

    vars.add(Variable<String>(conversationId));
    final sql =
        'UPDATE conversations SET ${setParts.join(', ')} WHERE conversation_id = ?$idx';

    await customUpdate(
      sql,
      variables: vars,
      updates: {conversations},
    );
  }

  // ── Drift Row ↔ Domain Model 转换 ──

  ConversationsCompanion _toCompanion(ConversationModel m) {
    return ConversationsCompanion(
      conversationId: Value(m.conversationId),
      userId: Value(m.userId.toString()),
      type: Value(m.type.value),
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
      type: ConversationType.valueOf(data.type) ?? ConversationType.PRIVATE,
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
