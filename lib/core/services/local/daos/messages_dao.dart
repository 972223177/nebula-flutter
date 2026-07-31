import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/messages_table.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/models/message_search_result.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';

part 'messages_dao.g.dart';

/// 分页默认窗口大小（本地 IO 廉价,慷慨给）。
///
/// 选择 100 的理由:
/// - IM 聊天单屏 ≈ 8 条,100 条 ≈ 12 屏,向上滚动 12 屏才需要拉下一页
/// - Drift Stream 重新计算成本与 limit 线性相关,100 是平衡点
/// - 超过此值用户体验不到差别,徒增 DB 压力
const int kDefaultPageLimit = 100;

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
  /// 注意:`userId` 形参当前不参与 SQL 过滤。多用户隔离依赖
  /// conversationId 在"按用户对/群"维度上全局唯一（单聊 ID 含双方 uid、
  /// 群 ID 由服务端分配），因此跨用户经已知 conversationId 误读消息的实际
  /// 风险极低；已在 `friend_requests`/`conversations` 表落实 userId 隔离。
  /// 若后续需要更严格的消息级隔离，应为此表增加 `user_id` 列并在查询过滤。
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
      ..orderBy([_sortBySortKeyDesc, _stableLocalIdAsc]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 一次性读取指定会话最近的 [limit] 条消息（不订阅 Stream）。
  ///
  /// 用于 DynamicContextSelector 上下文选择：仅需最近若干条候选，
  /// 避免 [watchByConversation] 一次载入全表（超大会话会全量读 + 阻塞主 isolate，
  /// 见 P-2）。排序与 [watchByConversation] 一致（sortKey DESC + localId ASC），
  /// 故返回的列表中 `msgs[0]` 为最新消息、`msgs.last` 为最旧。
  Future<List<MessageModel>> listRecentByConversation(
    String conversationId, {
    int limit = kDefaultPageLimit,
  }) async {
    final rows = await (select(messages)
          ..where((m) => m.conversationId.equals(conversationId))
          ..orderBy([_sortBySortKeyDesc, _stableLocalIdAsc])
          ..limit(limit))
        .get();
    return rows.map(_toModel).toList(growable: false);
  }

  /// 订阅指定会话的"分页窗口"(向上滚动加载历史用)。
  ///
  /// **设计动机**:
  /// - 一次订阅全表(万级)会触发 Drift 持续重算,UI 滚动会卡
  /// - 聊天 UI 只需当前可视区域 + 上下各几屏
  /// - 本地 SQLite IO 廉价,**慷慨给 limit**(默认 100,而非 20)
  ///
  /// **入参**:
  /// - [conversationId] 会话 ID
  /// - [beforeSortKey] 仅拉 sortKey 严格小于此值的消息(向上翻历史)
  ///   - `null` 表示拉"最新"窗口(等同 `watchByConversation` 但带 limit)
  /// - [limit] 窗口大小,默认 [kDefaultPageLimit]=100
  ///
  /// **排序**:与 [watchByConversation] 一致(sortKey DESC + localId ASC),
  /// 保持 sortKey 跨页连续。
  ///
  /// **Stream 行为**:与 [watchByConversation] 相同,数据库变更触发新一帧。
  /// 注意:窗口是基于当前 DB 快照,新增消息如 sortKey > beforeSortKey
  /// (即"新消息")会被排除;需结合 `watchByConversation` 单独订阅新消息。
  Stream<List<MessageModel>> watchPage(
    String conversationId, {
    int? beforeSortKey,
    int limit = kDefaultPageLimit,
  }) {
    assert(limit > 0, 'limit must be positive');
    // sortKey = COALESCE(server_ts, client_ts)
    // 之前用 drift Expression + isSmallerThanValue,CustomExpression<int>
    // 无法与 int 值直接比较(类型推断错),改用 customSelect 直写 SQL。
    final sql = StringBuffer(
      'SELECT * FROM messages WHERE conversation_id = ?',
    );
    final variables = <Variable<Object>>[Variable.withString(conversationId)];
    if (beforeSortKey != null) {
      sql.write(' AND COALESCE(server_ts, client_ts) < ?');
      variables.add(Variable.withInt(beforeSortKey));
    }
    sql.write(' ORDER BY COALESCE(server_ts, client_ts) DESC, local_id ASC LIMIT ?');
    variables.add(Variable.withInt(limit));

    return customSelect(
      sql.toString(),
      variables: variables,
      readsFrom: {messages},
    ).watch().map((rows) {
      return rows.map((row) {
        // customSelect 不应用 TypeConverter,status 字段读出来是 int,
        // 手动用 MessageStatusConverter 转换
        final statusInt = row.read<int>('status');
        final status = const MessageStatusConverter().fromSql(statusInt);
        return _toModel(Message(
          localId: row.read<String>('local_id'),
          conversationId: row.read<String>('conversation_id'),
          msgId: row.readNullable<int>('msg_id'),
          senderUid: row.read<int>('sender_uid'),
          content: row.read<String>('content'),
          messageType: row.read<int>('message_type'),
          status: status,
          clientTs: row.read<int>('client_ts'),
          serverTs: row.readNullable<int>('server_ts'),
          receiverUid: row.readNullable<int>('receiver_uid'),
          seq: row.readNullable<int>('seq'),
        ));
      }).toList(growable: false);
    });
  }

  // ── 排序片段(避免在 watchByConversation / watchPage 重复) ──
  // 注:Drift 的 orderBy 期望 `(m) => OrderingTerm` 函数,
  // 把这两个作为方法引用(函数对象)传入。

  /// `sortKey DESC` —— 业务时间倒序(serverTs 优先,缺失时退化到 clientTs)。
  ///
  /// CustomExpression 直写 SQL,等价于 COALESCE(server_ts, client_ts) DESC。
  /// 避坑:drift 的 `coalesce` 顶层函数要求 `T extends Object`,而
  /// serverTs/clientTs 是 `IntColumn`(可空),类型不匹配;`customExpression`
  /// 是类不是函数。改用 CustomExpression 直接拼列名(SQL 标识符
  /// 都是 Drift 内部名,跨方言无差异)。
  OrderingTerm _sortBySortKeyDesc($MessagesTable m) => OrderingTerm(
        expression: const CustomExpression<int>(
          'COALESCE(server_ts, client_ts)',
        ),
        mode: OrderingMode.desc,
      );

  /// `localId ASC` —— 同 sortKey 内按 localId 升序,稳定排序。
  OrderingTerm _stableLocalIdAsc($MessagesTable m) =>
      OrderingTerm.asc(m.localId);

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

  /// 按 msgId 批量查本地映射（pull 去重用）。
  ///
  /// 服务端返回的 `ChatMessage` 不含 `clientMessageId`，无法关联本地乐观消息的
  /// `localId`；但每条消息有全局唯一的 `msgId`。pull 落库前先用本方法把已存在
  /// `msgId` 映射回原 `localId` 与其当前状态，传给 [MessageModel.fromProto]，
  /// 这样：
  ///   - 复用原 PK(`localId`) 覆盖，避免同一条消息因 PK 不同而重复落库
  ///     （表现为两条重叠气泡）；
  ///   - 沿用原状态，避免已读(`read`)消息被 pull 回落成 `sent` 单勾的视觉回退。
  ///
  /// 返回 `msgId → (localId, status)`；[msgIds] 中不存在于本地或 ≤0 的不在返回内。
  Future<Map<int, ({String localId, MessageStatus status})>>
      findExistingByMsgIds(
    String conversationId,
    Iterable<int> msgIds,
  ) async {
    final ids = msgIds.where((id) => id > 0).toList(growable: false);
    if (ids.isEmpty) return const {};
    final rows = await (selectOnly(messages)
          ..addColumns([
            messages.msgId,
            messages.localId,
            messages.status,
          ])
          ..where(
            messages.conversationId.equals(conversationId) &
                messages.msgId.isIn(ids),
          ))
        .get();
    final map = <int, ({String localId, MessageStatus status})>{};
    for (final row in rows) {
      final msgId = row.read<int>(messages.msgId);
      if (msgId == null) continue;
      final status = const MessageStatusConverter().fromSql(
        row.read<int>(messages.status) ?? MessageStatus.sending.index,
      );
      map[msgId] = (
        localId: row.read<String>(messages.localId) ?? '',
        status: status,
      );
    }
    return map;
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

  /// 全文搜索消息内容(Phase 6 G 任务)。
  ///
  /// **FTS5 搜索**:
  /// - 使用 `messages_fts` 影子表(由 [Fts5Setup] 创建 + 3 触发器同步)
  /// - query 支持 FTS5 语法:`hello world`(包含两个词)、`hello*`(前缀)
  ///   `"exact phrase"`(短语)、`hello NOT world`(排除)
  /// - 高亮:`snippet()` 用 `<b>...</b>` 包裹匹配项
  ///
  /// **结果字段**:
  /// - [MessageSearchResult] 包含 localId / conversationId / senderUid / sortKey /
  ///   原 content / 截取的高亮片段(`<b>...</b>` 包裹匹配)
  ///
  /// **入参**:
  /// - [query] 用户搜索词(空字符串返回空列表,不去做空查询浪费 DB)
  /// - [conversationId] 可选,只搜某会话;`null` = 跨会话全局搜
  /// - [limit] 最多返回条数,默认 50
  ///
  /// **性能**:FTS5 索引查询,O(log n),远快于 `content LIKE '%xxx%'`
  Future<List<MessageSearchResult>> searchByContent(
    String query, {
    String? conversationId,
    int limit = 50,
  }) async {
    if (query.trim().isEmpty) return const [];
    assert(limit > 0, 'limit must be positive');

    // 直写 SQL:用 FTS5 MATCH + snippet 函数(Drift 不直接支持 virtual table join)
    // 通过 fts 表搜到匹配的 rowid,再 join messages 表拿到 senderUid/content
    // 等字段(fts 影子表只索引 content/conversation_id/sender_uid,业务完整
    // 字段还需从 messages 表读)。
    //
    // 注:snippet 函数的字符串参数用单引号(SQLite 标准),不能双引号
    // (双引号在 SQLite 是 identifier 引用,会被解析为列名)。
    final ftsQuery = escapeFtsQuery(query);
    final sql = StringBuffer(
      "SELECT m.local_id, m.conversation_id, m.sender_uid, "
      'm.server_ts, m.client_ts, m.content, '
      "snippet(messages_fts, 0, '<b>', '</b>', '...', 16) AS snippet "
      'FROM messages_fts '
      'JOIN messages m ON m.rowid = messages_fts.rowid '
      'WHERE messages_fts MATCH ?',
    );
    final variables = <Variable<Object>>[Variable.withString(ftsQuery)];
    if (conversationId != null) {
      sql.write(' AND m.conversation_id = ?');
      variables.add(Variable.withString(conversationId));
    }
    sql.write(' ORDER BY COALESCE(m.server_ts, m.client_ts) DESC LIMIT ?');
    variables.add(Variable.withInt(limit));

    final rows = await customSelect(
      sql.toString(),
      variables: variables,
      readsFrom: {messages},
    ).get();

    return rows.map((row) {
      return MessageSearchResult(
        localId: row.read<String>('local_id'),
        conversationId: row.read<String>('conversation_id'),
        senderUid: row.read<int>('sender_uid'),
        sortKey: row.read<int?>('server_ts') ?? row.read<int>('client_ts'),
        content: row.read<String>('content'),
        snippet: row.read<String>('snippet'),
      );
    }).toList(growable: false);
  }

  /// FTS5 用户查询转义(防特殊字符改变查询语义)。
  ///
  /// FTS5 query 语法中这些字符有特殊含义,需**用双引号包整个 token** 转义:
  ///   - `"` 短语引用
  ///   - `*` 前缀匹配
  ///   - `(` `)` 组合
  ///   - `:` 列名限定符
  ///
  /// 注意:FTS5 不支持反斜杠转义(`\"` 仍视为特殊字符),必须用双引号包裹。
  /// 例:`alpha-bravo` → `"alpha-bravo"`
  /// 多个词之间用空格分隔(OR 语义),不会被双引号整体包成 phrase:
  /// `hello world` → `"hello" "world"`(两个独立 token)
  String escapeFtsQuery(String raw) {
    // 按空格拆 token,每个 token 用双引号包,内部双引号转义为两个双引号
    return raw
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => '"${t.replaceAll('"', '""')}"')
        .join(' ');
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
      messageType: Value(m.messageType.value),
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
      messageType:
          ChatContentType.valueOf(data.messageType) ?? ChatContentType.TEXT,
      status: data.status, // MessageStatusConverter 自动反序列化
      clientTs: data.clientTs,
      serverTs: data.serverTs,
      receiverUid: data.receiverUid,
      seq: data.seq,
    );
  }
}

// MessageSearchResult 已移至 features/chat/data/models/
