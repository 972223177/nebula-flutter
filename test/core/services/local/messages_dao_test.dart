import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';

/// 模拟服务端 `ChatMessage` proto（[MessageModel.fromProto] 动态读取这些字段）。
class _FakeProto {
  _FakeProto({
    required this.msgId,
    required this.conversationId,
    required this.senderUid,
    required this.content,
  });
  final dynamic msgId;
  final String conversationId;
  final dynamic senderUid;
  final String content;
  // 以下为 fromProto 动态读取的字段，测试桩默认 null（走 fromProto 默认值）。
  dynamic messageType;
  dynamic clientTs;
  dynamic serverTs;
  dynamic receiverUid;
}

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
    await db.messagesDao.upsert(const MessageModel(
      localId: 'old',
      conversationId: 'conv-1',
      senderUid: 200,
      content: 'old',
      status: MessageStatus.sending,
      clientTs: 1000,
    ));
    await db.messagesDao.upsert(const MessageModel(
      localId: 'mid',
      conversationId: 'conv-1',
      senderUid: 200,
      content: 'mid',
      status: MessageStatus.sending,
      clientTs: 2000,
    ));
    await db.messagesDao.upsert(const MessageModel(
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
    await db.messagesDao.upsert(const MessageModel(
      localId: 'optimistic',
      conversationId: 'conv-1',
      senderUid: 100,
      content: 'hello',
      status: MessageStatus.sending,
      clientTs: 3000,
    ));
    // 2. 旧消息(已回写):seq=1,serverTs=1000
    await db.messagesDao.upsert(const MessageModel(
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
    await db.messagesDao.upsert(const MessageModel(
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
    await db.messagesDao.upsert(const MessageModel(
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
    await db.messagesDao.upsert(const MessageModel(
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

  // ─────────────────────────────────────────────────────────────────
  // G 任务:watchPage 分页 + FTS5 搜索
  // ─────────────────────────────────────────────────────────────────

  group('watchPage 分页', () {
    /// 灌入 250 条消息,clientTs 从 1000 递增。
    Future<void> seed250Messages() async {
      for (int i = 0; i < 250; i++) {
        await db.messagesDao.upsert(MessageModel(
          localId: 'm-$i',
          conversationId: 'conv-page',
          senderUid: 100,
          content: 'msg $i',
          status: MessageStatus.sent,
          clientTs: 1000 + i,
          serverTs: 1000 + i,
        ));
      }
    }

    test('beforeSortKey=null + limit=100 → 最新 100 条(sortKey DESC)', () async {
      await seed250Messages();
      final list = await db.messagesDao
          .watchPage('conv-page', limit: 100)
          .first;
      expect(list, hasLength(100));
      // 最新 100 条 clientTs 范围 1150..1249
      expect(list.first.localId, equals('m-249'));
      expect(list.last.localId, equals('m-150'));
    });

    test('beforeSortKey=1300 + limit=100 → 1150..1249 范围', () async {
      await seed250Messages();
      // 拿 sortKey=1300 作为上界,期望 clientTs<1300 中最新 100 条
      final list = await db.messagesDao
          .watchPage('conv-page', beforeSortKey: 1300, limit: 100)
          .first;
      expect(list, hasLength(100));
      expect(list.first.localId, equals('m-249'));
      expect(list.last.localId, equals('m-150'));
    });

    test('beforeSortKey=1200 → 严格小于 1200 的最新 100 条', () async {
      await seed250Messages();
      // 250 条,clientTs=1000+i(i=0..249),即 1000..1249
      // beforeSortKey=1200 → ts<1200 中最新 100 条 = m-199..m-100(ts=1199..1100)
      final list = await db.messagesDao
          .watchPage('conv-page', beforeSortKey: 1200, limit: 100)
          .first;
      expect(list, hasLength(100));
      expect(list.first.localId, equals('m-199'));
      expect(list.last.localId, equals('m-100'));
    });

    test('跨页连续:第 1 页末尾 sortKey = 第 2 页首条 sortKey + 1', () async {
      await seed250Messages();
      final page1 = await db.messagesDao
          .watchPage('conv-page', limit: 100)
          .first;
      // 翻页 anchor = 第 1 页最末条的 sortKey
      final anchor = page1.last.sortKey;
      final page2 = await db.messagesDao
          .watchPage('conv-page', beforeSortKey: anchor, limit: 100)
          .first;
      // 严格 < anchor,无重复
      expect(page2.first.sortKey, lessThan(anchor));
      expect(page2.length, equals(100));
      // 无重复
      final page1Ids = page1.map((m) => m.localId).toSet();
      final page2Ids = page2.map((m) => m.localId).toSet();
      expect(page1Ids.intersection(page2Ids), isEmpty);
    });

    test('limit 大于总条数 → 返回全部', () async {
      await seed250Messages();
      final list = await db.messagesDao
          .watchPage('conv-page', limit: 500)
          .first;
      expect(list, hasLength(250));
    });

    test('空会话 → 返回空列表', () async {
      final list = await db.messagesDao
          .watchPage('conv-empty', limit: 100)
          .first;
      expect(list, isEmpty);
    });

    test('limit=0 触发 assert', () async {
      expect(
        () => db.messagesDao.watchPage('conv-page', limit: 0),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('searchByContent FTS5', () {
    setUp(() async {
      // 灌入混合数据:3 个会话,文本各不相同。
      // 注意:每条 localId 必须唯一(主键),否则 upsert 覆盖。
      for (final entry in [
        ['c-1-msg-1', 'c-1', 100, 'Hello world from Alice'],
        ['c-1-msg-2', 'c-1', 200, 'Hi there, hello back'],
        ['c-1-msg-3', 'c-1', 100, 'How are you today'],
        ['c-2-msg-1', 'c-2', 300, 'Coffee at 3pm?'],
        ['c-2-msg-2', 'c-2', 300, 'Coffee was great, see you tomorrow'],
        ['c-3-msg-1', 'c-3', 400, 'Good morning everyone'],
      ]) {
        await db.messagesDao.upsert(MessageModel(
          localId: entry[0] as String,
          conversationId: entry[1] as String,
          senderUid: entry[2] as int,
          content: entry[3] as String,
          status: MessageStatus.sent,
          clientTs: 1000,
          serverTs: 1000,
        ));
      }
    });

    test('基本词搜:跨会话搜 "hello" → 2 条命中', () async {
      final results = await db.messagesDao.searchByContent('hello');
      expect(results, hasLength(2));
      // 两条都含 hello
      for (final r in results) {
        expect(r.content.toLowerCase(), contains('hello'));
      }
    });

    test('FTS5 snippet 高亮:命中词用 <b> 包裹', () async {
      final results = await db.messagesDao.searchByContent('hello');
      // 至少一条 snippet 应包含 <b>hello</b>(case-insensitive)
      final withHighlight = results.where((r) => r.snippet.toLowerCase().contains('<b>hello</b>'));
      expect(withHighlight, isNotEmpty);
    });

    test('conversationId 过滤:只搜 c-2 → 命中 "coffee" 2 条', () async {
      final results = await db.messagesDao.searchByContent(
        'coffee',
        conversationId: 'c-2',
      );
      expect(results, hasLength(2));
      for (final r in results) {
        expect(r.conversationId, equals('c-2'));
      }
    });

    test('无匹配 → 返回空', () async {
      final results = await db.messagesDao.searchByContent('xyz-not-found');
      expect(results, isEmpty);
    });

    test('空 query → 返回空(不浪费 DB)', () async {
      expect(await db.messagesDao.searchByContent(''), isEmpty);
      expect(await db.messagesDao.searchByContent('   '), isEmpty);
    });

    test('大小写不敏感(unicode61 默认行为)', () async {
      final lower = await db.messagesDao.searchByContent('hello');
      final upper = await db.messagesDao.searchByContent('HELLO');
      expect(upper, hasLength(lower.length));
    });

    test('FTS 触发器:新增消息立即可搜', () async {
      // 触发器应在 INSERT 时同步到 messages_fts,无需手动维护
      await db.messagesDao.upsert(const MessageModel(
        localId: 'c-1-msg-new',
        conversationId: 'c-1',
        senderUid: 100,
        content: 'A new searchable message: alpha-bravo',
        status: MessageStatus.sent,
        clientTs: 2000,
        serverTs: 2000,
      ));
      final results = await db.messagesDao.searchByContent('alpha-bravo');
      expect(results, hasLength(1));
      expect(results[0].content, contains('alpha-bravo'));
    });

    test('FTS 触发器:删除消息后不再被搜到', () async {
      // 已有 2 条含 alice
      expect(await db.messagesDao.searchByContent('alice'), hasLength(1));
      await db.messagesDao.deleteById('c-1-msg-1');
      // 删后 0 条
      final results = await db.messagesDao.searchByContent('alice');
      expect(results, isEmpty);
    });

    test('FTS 触发器:更新消息内容后新内容可搜', () async {
      // 原 "Hello world from Alice" → 改为 "Goodbye world"
      await db.messagesDao.upsert(const MessageModel(
        localId: 'c-1-msg-1',
        conversationId: 'c-1',
        senderUid: 100,
        content: 'Goodbye world from Alice',
        status: MessageStatus.sent,
        clientTs: 1000,
        serverTs: 1000,
      ));
      // "hello" 现在只剩 1 条(bob 那条)
      expect(await db.messagesDao.searchByContent('hello'), hasLength(1));
      // "goodbye" 应能搜到
      final results = await db.messagesDao.searchByContent('goodbye');
      expect(results, hasLength(1));
    });

    test('limit 生效', () async {
      // 'hello' 命中 2 条("Hello world from Alice" + "Hi there, hello back")
      final results = await db.messagesDao.searchByContent('hello', limit: 1);
      expect(results, hasLength(1));
    });

    test('结果按 sortKey DESC 排序', () async {
      // 现有 3 条都含 hello 的:hello world/Hi there hello/hello from the future?
      // 实际只有 c-1-msg-1 (Hello world) + c-1-msg-2 (Hi there, hello)
      // 加一条更新的:
      await db.messagesDao.upsert(const MessageModel(
        localId: 'c-1-msg-newer',
        conversationId: 'c-1',
        senderUid: 100,
        content: 'hello from the future',
        status: MessageStatus.sent,
        clientTs: 9000,
        serverTs: 9000,
      ));
      final results = await db.messagesDao.searchByContent('hello');
      // sortKey DESC:9000 排第一
      expect(results.first.localId, equals('c-1-msg-newer'));
    });

    test('特殊字符:含连字符的查询应被正确 tokenize', () async {
      // seed 一条含 alpha-bravo 的消息(setUp 没这条)
      await db.messagesDao.upsert(const MessageModel(
        localId: 'c-1-msg-dash',
        conversationId: 'c-1',
        senderUid: 100,
        content: 'A new searchable message: alpha-bravo',
        status: MessageStatus.sent,
        clientTs: 2000,
        serverTs: 2000,
      ));
      // escapeFtsQuery 把 "alpha-bravo" → "\"alpha-bravo\""(FTS5 短语引用)
      final results = await db.messagesDao.searchByContent('alpha-bravo');
      expect(results, hasLength(1));
    });
  });

  group('findExistingByMsgIds 与 pull 去重', () {
    test('命中已存在 msgId 返回原 localId 与当前状态', () async {
      await db.messagesDao.upsert(const MessageModel(
        localId: 'orig',
        msgId: 10,
        conversationId: 'conv-1',
        senderUid: 100,
        content: 'hi',
        status: MessageStatus.read,
        clientTs: 1000,
        serverTs: 1000,
      ));

      final map = await db.messagesDao.findExistingByMsgIds('conv-1', [10]);
      expect(map, hasLength(1));
      expect(map[10]?.localId, equals('orig'));
      expect(map[10]?.status, equals(MessageStatus.read));
    });

    test('未命中(未知 msgId / 空列表 / msgId≤0)返回空', () async {
      await db.messagesDao.upsert(const MessageModel(
        localId: 'orig',
        msgId: 10,
        conversationId: 'conv-1',
        senderUid: 100,
        content: 'hi',
        status: MessageStatus.sent,
        clientTs: 1000,
        serverTs: 1000,
      ));

      expect(await db.messagesDao.findExistingByMsgIds('conv-1', [999]), isEmpty);
      expect(await db.messagesDao.findExistingByMsgIds('conv-1', []), isEmpty);
      expect(await db.messagesDao.findExistingByMsgIds('conv-1', [0]), isEmpty);
    });

    test('pull 回已存在 msgId 的消息不重复落库且沿用原状态', () async {
      // 1. 本地已有一条(自己发的乐观消息被服务端确认,状态 read)
      await db.messagesDao.upsert(const MessageModel(
        localId: 'orig',
        msgId: 10,
        conversationId: 'conv-1',
        senderUid: 100,
        content: 'hi',
        status: MessageStatus.read,
        clientTs: 1000,
        serverTs: 1000,
      ));

      // 2. 模拟服务端 pull 回同一条(msgId=10,pull 路径默认 status=sent)
      final existing =
          await db.messagesDao.findExistingByMsgIds('conv-1', [10]);
      final pulled = mapPulledMessages(
        [
          _FakeProto(
            msgId: 10,
            conversationId: 'conv-1',
            senderUid: 100,
            content: 'hi',
          ),
        ],
        existing,
      );
      await db.messagesDao.upsertBatch(pulled);

      // 3. 断言:仍只有一行,复用原 localId、沿用 read 状态(不回退为 sent)
      final rows = await db.messagesDao
          .watchByConversation('conv-1', userId: '100')
          .first;
      expect(rows, hasLength(1), reason: '不应产生重复气泡');
      expect(rows.first.localId, equals('orig'));
      expect(rows.first.status, equals(MessageStatus.read));
    });
  });

  group('kDefaultPageLimit 常量', () {
    test('值为 100(本地 IO 廉价,慷慨给)', () {
      expect(kDefaultPageLimit, equals(100));
    });
  });
}
