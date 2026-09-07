import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/core/services/local/database.dart';

import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

/// 验证 `ConversationsDao._toModel` 的 type 映射（2026-08-15 从
/// `ConversationModel.fromDrift` 下沉到 DAO 层后，正确性由 DAO 测试承接）。
///
/// 行为契约：
/// - type 整型枚举值经 `ConversationType.valueOf` 映射（2→GROUP）
/// - type=0 存库后 valueOf(0)=CONVERSATION_TYPE_UNKNOWN 如实映射，非回落
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  /// 等待异步 stream 事件静默（内存库 + Drift 表级 watch，毫秒级完成）。
  Future<void> pump([int ms = 80]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  test('upsert+watch 整型 type 映射 (2→GROUP)', () async {
    await db
        .into(db.conversations)
        .insert(const ConversationsCompanion(
          conversationId: Value('c'),
          userId: Value('1'),
          type: Value(2),
          lastUpdatedAt: Value(0),
        ));
    final all = await db.conversationsDao.watchAll('1').first;
    expect(all.single.type, ConversationType.GROUP);
  });

  test('type=0 存库经 valueOf(0) 如实映射为 UNKNOWN（非回落）', () async {
    await db
        .into(db.conversations)
        .insert(const ConversationsCompanion(
          conversationId: Value('c0'),
          userId: Value('1'),
          type: Value(0),
          lastUpdatedAt: Value(0),
        ));
    final all = await db.conversationsDao.watchAll('1').first;
    expect(all.single.type, ConversationType.CONVERSATION_TYPE_UNKNOWN);
  });

  group('upsertAllPreservingUnread (启动链路 P0-1′)', () {
    test('批量写入 应 保留已有行 unreadCount 且为缺失行走 INSERT 兜底', () async {
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c1',
        userId: 42,
        type: ConversationType.PRIVATE,
        name: 'Alice',
        lastMessagePreview: 'old',
        lastUpdatedAt: 1000,
        unreadCount: 3,
      ));

      await db.conversationsDao.upsertAllPreservingUnread(const [
        ConversationModel(
          conversationId: 'c1', // 已存在：更新元数据、保留本地 unreadCount
          userId: 42,
          type: ConversationType.PRIVATE,
          name: 'Alice',
          lastMessagePreview: 'new',
          lastUpdatedAt: 2000,
          unreadCount: 0, // 服务端值，不得覆盖本地 3
        ),
        ConversationModel(
          conversationId: 'c2', // 不存在：INSERT 兜底
          userId: 42,
          type: ConversationType.GROUP,
          name: '群',
          lastMessagePreview: '',
          lastUpdatedAt: 2000,
          unreadCount: 1,
        ),
      ]);

      final all = await db.conversationsDao.watchAll('42').first;
      expect(all.length, 2);
      final c1 = all.firstWhere((c) => c.conversationId == 'c1');
      expect(c1.lastMessagePreview, 'new');
      expect(c1.unreadCount, 3, reason: '批量路径应保留本地未读数');
      final c2 = all.firstWhere((c) => c.conversationId == 'c2');
      expect(c2.unreadCount, 1, reason: '缺失行走 INSERT 全量写入');
    });
  });

  group('upsertForPush (缺陷 C-1)', () {
    Future<void> seed() async {
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c1',
        userId: 42,
        type: ConversationType.PRIVATE,
        name: 'Alice',
        lastMessagePreview: 'old',
        lastUpdatedAt: 1000,
        unreadCount: 3,
      ));
    }

    /// 构造一条 push 路径的会话模型(unreadCount 字段被 upsertForPush 忽略)。
    ConversationModel pushModel({String? name}) => ConversationModel(
          conversationId: 'c1',
          userId: 42,
          type: ConversationType.PRIVATE,
          name: name,
          lastMessagePreview: 'new',
          lastMessageTs: 2000,
          lastUpdatedAt: 2000,
          unreadCount: 0,
        );

    test('已存在会话 delta=1 应单次 Stream 重发并原子累加未读', () async {
      await seed();
      await pump(); // 等 upsert 引发的表事件静默

      final emissions = <List<ConversationModel>>[];
      final sub = db.conversationsDao.watchAll('42').listen(emissions.add);
      addTearDown(sub.cancel);
      await pump(); // 初始帧
      expect(emissions, isNotEmpty);
      final before = emissions.length;

      await db.conversationsDao
          .upsertForPush(pushModel(name: 'Alice'), unreadDelta: 1);
      await pump();
      await pump();

      // C-1 核心断言:合并为单条 UPSERT,一次写只应触发一次 Stream 重发。
      expect(emissions.length, before + 1,
          reason: '单条合并 UPSERT 只应触发一次 conversations watch 重发');

      final row = emissions.last.single;
      expect(row.unreadCount, 4, reason: '未读应原子累加 3→4');
      expect(row.lastMessagePreview, 'new');
      expect(row.lastMessageTs, 2000);
      // delta>0 时 last_updated_at 取 serverClock.nowMs()（与原 incrementUnread 语义一致）
      expect(row.lastUpdatedAt, greaterThanOrEqualTo(2000));
      expect(row.name, 'Alice');
    });

    test('已存在会话 delta=0 应不触碰 unreadCount（原语义回归）', () async {
      await seed();
      await pump();

      await db.conversationsDao
          .upsertForPush(pushModel(name: 'Alice'), unreadDelta: 0);
      await pump();

      final row = (await db.conversationsDao.findById('c1'))!;
      expect(row.unreadCount, 3, reason: 'delta=0 时未读不得被覆盖');
      expect(row.lastMessagePreview, 'new');
      expect(row.lastUpdatedAt, 2000, reason: 'delta=0 时 lastUpdatedAt 用入参');
    });

    test('name=null 应保留 DB 原值且未读照常累加', () async {
      await seed();
      await pump();

      await db.conversationsDao
          .upsertForPush(pushModel(name: null), unreadDelta: 2);
      await pump();

      final row = (await db.conversationsDao.findById('c1'))!;
      expect(row.name, 'Alice', reason: 'name=null 应保留 DB 原值');
      expect(row.unreadCount, 5, reason: 'delta=2 应原子累加 3→5');
    });

    test('行不存在时应 INSERT 新会话（unread 取 delta）', () async {
      await db.conversationsDao
          .upsertForPush(pushModel(name: 'Bob'), unreadDelta: 1);
      await pump();

      final row = (await db.conversationsDao.findById('c1'))!;
      expect(row.unreadCount, 1, reason: 'INSERT 路径 unread 应取 delta');
      expect(row.name, 'Bob');
      expect(row.lastMessagePreview, 'new');
      expect(row.type, ConversationType.PRIVATE);
    });

    test('并发 upsertForPush(delta=1) 累加不丢（原子冲突累加）', () async {
      await seed();
      await pump();

      await Future.wait(List.generate(5, (_) async {
        await db.conversationsDao
            .upsertForPush(pushModel(name: 'Alice'), unreadDelta: 1);
      }));
      await pump();

      final row = (await db.conversationsDao.findById('c1'))!;
      expect(row.unreadCount, 8, reason: '5 次并发冲突 UPSERT 应各累加 1（3→8）');
    });
  });
}
