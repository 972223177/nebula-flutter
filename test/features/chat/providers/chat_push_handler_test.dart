import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/chat/providers/chat_push_handler.dart';

// ── Fakes ──

/// spy DAO：计数 upsert / upsertBatch 调用次数（C-2 核心断言：批量收敛）。
class SpyMessagesDao extends MessagesDao {
  SpyMessagesDao(super.db);

  int upsertCalls = 0;
  int upsertBatchCalls = 0;
  final List<List<MessageModel>> batchPayloads = [];

  @override
  Future<void> upsert(MessageModel model) {
    upsertCalls++;
    return super.upsert(model);
  }

  @override
  Future<void> upsertBatch(List<MessageModel> msgs) {
    upsertBatchCalls++;
    batchPayloads.add(msgs);
    return super.upsertBatch(msgs);
  }
}

/// 处理器对 state 用 runtimeType.toString() duck-typing 判定，测试直接用
/// 真实 [ChatLoaded]（自 chat_notifier.dart 导入）。
ChatLoaded loadedState(List<MessageModel> msgs) => ChatLoaded(
      conversationId: _kConvId,
      displayTitle: '测试会话',
      messages: msgs,
      currentUserId: 1,
    );

/// 假 push 事件：handler 只 duck-type `.conversationId` 与 `.msgId.toInt()`。
class _FakePush {
  final String conversationId;
  final int msgIdInt;

  const _FakePush(this.conversationId, this.msgIdInt);

  _FakeInt64 get msgId => _FakeInt64(msgIdInt);
}

class _FakeInt64 {
  final int v;

  const _FakeInt64(this.v);

  int toInt() => v;
}

const _kConvId = 'c1';
const _kOtherConvId = 'c2';

List<MessageModel> _messages(int n, {int baseMsgId = 100}) => List.generate(
      n,
      (i) => MessageModel(
        localId: 'm$i',
        conversationId: _kConvId,
        msgId: baseMsgId + i,
        senderUid: 2,
        content: '消息 $i',
        status: MessageStatus.sent,
        clientTs: 1000 + i,
        serverTs: 1000 + i,
      ),
    );

void main() {
  late AppDatabase db;
  late SpyMessagesDao dao;
  late ProviderContainer container;
  late ChatPushHandler handler;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = SpyMessagesDao(db);
    container = ProviderContainer(overrides: [
      messagesDaoProvider.overrideWithValue(dao),
    ]);
    final handlerProvider = Provider<ChatPushHandler>(
      (ref) => ChatPushHandler(conversationId: _kConvId, ref: ref),
    );
    handler = container.read(handlerProvider);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
  });

  testWidgets('C-2 flushPendingAcks：N 条 pending 一次 upsertBatch 落库（零单条 upsert）',
      (tester) async {
    final msgs = _messages(3);
    handler.pendingAcks.addAll([100, 102, 999]); // 999 无匹配，应被忽略
    await tester.runAsync(() async {
      handler.flushPendingAcks(msgs);
      // 落库是 fire-and-forget，泵事件队列等写库完成。
      await Future<void>.delayed(Duration.zero);
      await db.customSelect('SELECT 1').get();
    });

    expect(dao.upsertCalls, 0,
        reason: 'flushPendingAcks 不应再逐条 upsert（C-2）');
    expect(dao.upsertBatchCalls, 1, reason: 'N 条 pending 应收敛为一次批量写');
    expect(dao.batchPayloads.single.length, 2,
        reason: '只有 msgId 匹配的 2 条（100/102）应落库');
    // DB 状态验证：两条均变为 delivered。
    final m0 = await db.messagesDao.findByClientId('m0');
    final m2 = await db.messagesDao.findByClientId('m2');
    expect(m0!.status, MessageStatus.delivered);
    expect(m2!.status, MessageStatus.delivered);
  });

  testWidgets('C-2 onDeliveryAck/onReadReceipt：窗口内 N 条事件合并为一次批量写',
      (tester) async {
    final msgs = _messages(4);
    final state = loadedState(msgs);
    await tester.runAsync(() async {
      // 3 条不同消息的 DELIVERY_ACK + 1 条与其中重复的 READ_RECEIPT。
      await handler.onDeliveryAck(
          const _FakePush(_kConvId, 100), state, isLoaded: true);
      await handler.onDeliveryAck(
          const _FakePush(_kConvId, 101), state, isLoaded: true);
      await handler.onReadReceipt(const _FakePush(_kConvId, 101), msgs);
      await handler.onDeliveryAck(
          const _FakePush(_kConvId, 102), state, isLoaded: true);

      // 窗口未结束：不写库。
      expect(dao.upsertBatchCalls, 0, reason: '150ms 窗口内不应写库');
      expect(dao.upsertCalls, 0);

      // 立即 flush（等价窗口 Timer 到期路径，供 notifier onDispose 复用）。
      await handler.disposeFlush();
    });

    expect(dao.upsertBatchCalls, 1,
        reason: '4 条状态更新应合并为一次 upsertBatch（C-2）');
    // 同一 msgId=101：delivered 后 read，后到覆盖先到 → read。
    final payload = dao.batchPayloads.single;
    expect(payload.length, 3);
    final byLocalId = {for (final m in payload) m.localId: m.status};
    expect(byLocalId['m0'], MessageStatus.delivered);
    expect(byLocalId['m1'], MessageStatus.read,
        reason: '同消息后到状态（read）应覆盖先到（delivered）');
    expect(byLocalId['m2'], MessageStatus.delivered);
  });

  testWidgets('C-2 微批窗口：Timer 到期自动 flush（不经 disposeFlush）',
      (tester) async {
    final msgs = _messages(2);
    final state = loadedState(msgs);
    await tester.runAsync(() async {
      await handler.onDeliveryAck(
          const _FakePush(_kConvId, 100), state, isLoaded: true);
      // 不调 disposeFlush，等窗口 Timer 自然到期。
      await Future<void>.delayed(kAckFlushWindow);
      await Future<void>.delayed(kAckFlushWindow);
    });

    expect(dao.upsertBatchCalls, 1, reason: '窗口 Timer 到期应自动批量落库');
    final m0 = await db.messagesDao.findByClientId('m0');
    expect(m0!.status, MessageStatus.delivered);
  });

  testWidgets('C-2 微批窗口：空 flush 幂等（无更新时不触发写库）', (tester) async {
    await tester.runAsync(() async {
      await handler.disposeFlush();
    });
    expect(dao.upsertBatchCalls, 0, reason: '无 pending 更新时 flush 应 no-op');
  });

  testWidgets('C-2 非本会话 push / 未加载缓存：不触发写库', (tester) async {
    final msgs = _messages(2);
    final state = loadedState(msgs);
    await tester.runAsync(() async {
      // 非本会话：直接忽略。
      await handler.onDeliveryAck(
          const _FakePush(_kOtherConvId, 100), state, isLoaded: true);
      await handler.onReadReceipt(const _FakePush(_kOtherConvId, 100), msgs);
      // state 未就绪：缓存到 pendingAcks 等回放。
      await handler.onDeliveryAck(
          const _FakePush(_kConvId, 100), null, isLoaded: false);
      await handler.disposeFlush();

      expect(dao.upsertBatchCalls, 0, reason: '非本会话与未加载路径不应写库');
      expect(handler.pendingAcks, [100], reason: '未加载时应缓存 msgId 待回放');
    });
  });
}
