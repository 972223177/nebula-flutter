import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';

/// 验证 `MessagesDao.watchByConversation` 排序行为。
///
/// 排序契约:`sortKey DESC, localId ASC`
///   - sortKey = `COALESCE(server_ts, client_ts)` —— 业务真实时间
///   - 乐观消息(`seq=NULL`,仅 clientTs)排到最新位置
///   - 服务端回写 seq 后,消息位置不变(因为 sortKey 不依赖 seq)
///   - 同一 sortKey 内按 localId 升序,稳定排序
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  /// 等待 watch 推一帧达到最少条数的数据(单元测试场景不设超时,
  /// stream 的 firstWhere 在数据库推送时立即返回)。
  Future<List<MessageModel>> waitForFirst({int minCount = 1}) {
    return db.messagesDao
        .watchByConversation('conv-1', userId: '100')
        .firstWhere((rows) => rows.length >= minCount);
  }

  test('纯 clientTs 排序(模拟乐观消息):最新 clientTs 排首位', () async {
    // 三条消息,seq 全部为 null(乐观状态),仅 clientTs 决定顺序
    await db.messagesDao.upsert(MessageModel(
      localId: 'old',
      conversationId: 'conv-1',
      senderUid: 200,
      content: 'old',
      status: MessageStatus.sending,
      clientTs: 1000,
    ));
    await db.messagesDao.upsert(MessageModel(
      localId: 'mid',
      conversationId: 'conv-1',
      senderUid: 200,
      content: 'mid',
      status: MessageStatus.sending,
      clientTs: 2000,
    ));
    await db.messagesDao.upsert(MessageModel(
      localId: 'new',
      conversationId: 'conv-1',
      senderUid: 100,
      content: 'new',
      status: MessageStatus.sending,
      clientTs: 3000,
    ));

    final list = await waitForFirst(minCount: 3);
    expect(list.map((m) => m.localId).toList(), equals(['new', 'mid', 'old']));
  });

  test('seq 回写后位置不变(关键回归点)', () async {
    // 1. 乐观消息:seq=null,clientTs=3000
    await db.messagesDao.upsert(MessageModel(
      localId: 'optimistic',
      conversationId: 'conv-1',
      senderUid: 100,
      content: 'hello',
      status: MessageStatus.sending,
      clientTs: 3000,
    ));
    // 2. 旧消息(已回写):seq=1,serverTs=1000
    await db.messagesDao.upsert(MessageModel(
      localId: 'historical',
      conversationId: 'conv-1',
      senderUid: 200,
      content: 'old',
      status: MessageStatus.sent,
      clientTs: 1000,
      serverTs: 1000,
      seq: 1,
    ));

    final before = await waitForFirst(minCount: 2);
    expect(
      before.map((m) => m.localId).toList(),
      equals(['optimistic', 'historical']),
      reason: '乐观消息应排在最前(seq=NULL 不再导致跳位)',
    );

    // 3. 模拟服务端回写:seq=2,serverTs=3000(同 clientTs)
    await db.messagesDao.upsert(MessageModel(
      localId: 'optimistic',
      conversationId: 'conv-1',
      senderUid: 100,
      content: 'hello',
      status: MessageStatus.sent,
      clientTs: 3000,
      serverTs: 3000,
      seq: 2,
    ));

    // 等待 stream 推送新一帧
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final stream = db.messagesDao.watchByConversation('conv-1', userId: '100');
    final after = await stream.firstWhere((rows) {
      if (rows.length != 2) return false;
      final opt = rows.firstWhere((m) => m.localId == 'optimistic');
      return opt.seq == 2; // 等回写后的数据
    });

    expect(
      after.map((m) => m.localId).toList(),
      equals(['optimistic', 'historical']),
      reason: '服务端回写 seq 后位置应保持不变(回归点)',
    );
  });

  test('混合 serverTs/clientTs 排序:以业务时间为准', () async {
    // 历史消息:serverTs=5000,seq=10(比"新"消息的 seq 大很多)
    await db.messagesDao.upsert(MessageModel(
      localId: 'historical',
      conversationId: 'conv-1',
      senderUid: 200,
      content: 'old',
      status: MessageStatus.sent,
      clientTs: 4000,
      serverTs: 5000,
      seq: 10,
    ));
    // 乐观消息:serverTs=NULL,clientTs=9000(业务时间更新)
    await db.messagesDao.upsert(MessageModel(
      localId: 'optimistic',
      conversationId: 'conv-1',
      senderUid: 100,
      content: 'new',
      status: MessageStatus.sending,
      clientTs: 9000,
    ));

    final list = await waitForFirst(minCount: 2);
    // clientTs 9000 > serverTs 5000,乐观消息应排前
    expect(list.map((m) => m.localId).toList(), equals(['optimistic', 'historical']));
  });

  test('同 sortKey 内按 localId 升序(稳定排序)', () async {
    final base = 5000;
    for (final id in ['c', 'a', 'b']) {
      await db.messagesDao.upsert(MessageModel(
        localId: id,
        conversationId: 'conv-1',
        senderUid: 100,
        content: id,
        status: MessageStatus.sending,
        clientTs: base, // 完全相同的时间戳
      ));
    }

    final list = await waitForFirst(minCount: 3);
    expect(
      list.map((m) => m.localId).toList(),
      equals(['a', 'b', 'c']),
      reason: '同 sortKey 内 localId 升序,保证稳定排序',
    );
  });
}
