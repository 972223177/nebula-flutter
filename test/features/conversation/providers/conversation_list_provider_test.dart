import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import '../../../core/services/grpc/fakes/fake_grpc_caller.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────

class _FakeEngine extends FakeGrpcCaller {
  _FakeEngine();
}

/// Fake TokenManager(避免 AppInit 静态断言)
class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 42;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

class _FakeCodec extends GrpcCodec {
  _FakeCodec()
      : super(
          _FakeEngine(),
          unauthorizedHandler: GrpcUnauthorizedHandler(
            _FakeEngine(),
            refresh: () async {},
            getToken: () => null,
          ),
        );
}

class _FakeRepo extends ConversationRepository {
  _FakeRepo() : super(codec: _FakeCodec());
  ConvListResp? nextResp;
  Exception? nextError;

  @override
  Future<ConvListResp> list({int limit = 50, int cursor = 0, CancelToken? cancelToken}) async {
    if (nextError != null) throw nextError!;
    return nextResp ??
        ConvListResp(conversations: [
          ConversationBrief(
            conversationId: 'c1',
            type: ConversationType.PRIVATE,
            name: 'Alice',
            lastMessagePreview: 'hi',
            lastMessageTs: Int64(1000),
            lastUpdatedAt: Int64(1000),
          ),
        ]);
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────

/// 等待 Stream 第一帧推送到 state（最多 500ms）
Future<void> _waitForLoaded(
  ProviderContainer container, {
  int maxIterations = 20,
}) async {
  for (int i = 0; i < maxIterations; i++) {
    final s = container.read(conversationListProvider);
    if (s is ConvListLoaded) return;
    if (s is ConvListError) {
      fail('不应出现 ConvListError: ${s.message}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('异步操作在 ${maxIterations * 25}ms 内未能完成');
}

// ── Tests ─────────────────────────────────────────────────────────────────

void main() {
  group('ConversationListNotifier SSOT', () {
    late AppDatabase db;
    late _FakeRepo repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = _FakeRepo();
    });

    tearDown(() async {
      await db.close();
    });

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        conversationRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        // P0 修复:pushEventDispatcherProvider 通过 grpcCodecProvider 拿
        // codec → engine.subscribe()。用 fake engine(无 isolate)的 broadcast
        // stream 替代真实 connect,避免测试中 push 流挂起。
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
    }

    test('build 初始状态 应返回 ConvListLoading', () {
      final c = buildContainer();
      // build 内部 microtask 跑 _fetchFromServer 之前,直接 read 拿到初始 state
      final s = c.read(conversationListProvider);
      expect(s, isA<ConvListLoading>());
      c.dispose();
    });

    test('auth=unknown 应 保持 ConvListLoading（不闪空态，启动链路 P1′）', () {
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authStatusProvider.overrideWithValue(AuthStatus.unknown),
        conversationRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
      addTearDown(c.dispose);

      final s = c.read(conversationListProvider);
      expect(s, isA<ConvListLoading>(),
          reason: 'tokenReconnect 在途时保持骨架，'
              '防止先闪「暂无会话」空态再切 shimmer 的双重过渡');
    });

    test('auth=unauthenticated 应 返回空 ConvListLoaded（真未登录态）', () {
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authStatusProvider.overrideWithValue(AuthStatus.unauthenticated),
        conversationRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
      addTearDown(c.dispose);

      final s = c.read(conversationListProvider) as ConvListLoaded;
      expect(s.conversations, isEmpty);
    });

    test('build 完成后 stream 第一帧 应返回 ConvListLoaded', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      // 触发 build
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      final s = c.read(conversationListProvider) as ConvListLoaded;
      // repo 默认返回 1 个 c1;stream 第一帧即新数据
      expect(s.conversations.length, equals(1));
      expect(s.conversations.first.conversationId, equals('c1'));
    });

    test('dao.upsert 后 stream 推 state 应反映新数据', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 直接写库,Stream 推 state
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c-new',
        userId: 42,
        type: ConversationType.PRIVATE,
        name: 'New',
        lastUpdatedAt: 5000,
        unreadCount: 0,
      ));

      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(conversationListProvider) as ConvListLoaded;
        if (s.conversations.any((conv) => conv.conversationId == 'c-new')) {
          expect(s.conversations.length, equals(2));
          return;
        }
      }
      fail('dao.upsert 后 stream 推 state 未在 500ms 内反映');
    });

    test('排序:未读优先 → lastUpdatedAt 降序', () async {
      // 不调用 repo.list() — 让 build 完成后 state 还是 ConvListLoading/Loaded 空
      repo.nextResp = ConvListResp(conversations: []);
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 写 3 条记录:已读旧、已读新、未读新
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'a', userId: 42, type: ConversationType.PRIVATE,
        name: 'A', lastUpdatedAt: 1000, unreadCount: 0,
      ));
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'b', userId: 42, type: ConversationType.PRIVATE,
        name: 'B', lastUpdatedAt: 2000, unreadCount: 0,
      ));
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c', userId: 42, type: ConversationType.PRIVATE,
        name: 'C', lastUpdatedAt: 3000, unreadCount: 1, // 未读
      ));

      // 等 stream 推三次新数据
      for (int i = 0; i < 20; i++) {
        final s = c.read(conversationListProvider) as ConvListLoaded;
        if (s.conversations.length == 3) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      final s = c.read(conversationListProvider) as ConvListLoaded;
      expect(s.conversations.length, equals(3));
      // c 未读(1) > a/b 已读(0) → c 排第一
      expect(s.conversations[0].conversationId, equals('c'));
      // a/b 之间按 lastUpdatedAt 降序
      expect(s.conversations[1].conversationId, equals('b'));
      expect(s.conversations[2].conversationId, equals('a'));
    });

    test('dao.upsert 累加 unreadCount 后 stream 推 state 应反映', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 模拟 push 事件入口:Notifier 内部 _onChatMessage 走 dao.upsert
      // 直接验证 dao.upsert 路径工作
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c1', userId: 42, type: ConversationType.PRIVATE,
        name: 'Alice', lastUpdatedAt: 9000, unreadCount: 5,
      ));

      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(conversationListProvider) as ConvListLoaded;
        if (s.conversations.isNotEmpty && s.conversations.first.unreadCount == 5) {
          expect(s.conversations.first.lastUpdatedAt, equals(9000));
          return;
        }
      }
      fail('dao.upsert 后 stream 推 state 未反映 unreadCount 累加');
    });

    // 注:ConvListError 路径不宜在此测试——SSOT 设计下 DAO stream 发射
    // 会在 microtask 抛 Error 后覆盖 state。并行发送错误+stream 推 UI 的
    // 同模式已在 chat_notifier_test.dart 的 sendMessage FAILED 测试中覆盖。
  });

  // ── 活跃 chat 期间 push 不增未读 ─────────────────────────────────────
  group('ConversationListNotifier 活跃 chat 屏蔽未读', () {
    late AppDatabase db;
    late _FakeRepo repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = _FakeRepo();
    });

    tearDown(() async {
      await db.close();
    });

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        conversationRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
    }

    ChatMessage mkMsg(String convId, {int serverTs = 1000, String content = 'hi'}) {
      return ChatMessage(
        conversationId: convId,
        senderUid: Int64(200),
        content: content,
        serverTs: Int64(serverTs),
      );
    }

    test('活跃 chat 期间 push:unreadCount 始终为 0', () async {
      repo.nextResp = ConvListResp(conversations: []);
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 模拟 chat 页面 mount → 注册活跃会话
      c.read(activeChatRegistryProvider.notifier).register('c1');

      // 模拟 5 条 push 到达(串行 await,模拟 push 真实顺序处理)
      final notifier = c.read(conversationListProvider.notifier);
      for (int i = 0; i < 5; i++) {
        await notifier.debugOnChatMessage(mkMsg('c1', serverTs: 1000 + i));
      }

      // 等 stream 推送所有变更
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final conv = await db.conversationsDao.findById('c1');
      expect(conv, isNotNull, reason: '会话应被 upsert 创建');
      expect(conv!.unreadCount, equals(0),
          reason: '活跃 chat 期间 push 不应累加未读');
    });

    test('退出 chat 后 push:unreadCount 累加', () async {
      repo.nextResp = ConvListResp(conversations: []);
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 1. 先在 chat 页面:push 不增未读
      c.read(activeChatRegistryProvider.notifier).register('c1');
      await c
          .read(conversationListProvider.notifier)
          .debugOnChatMessage(mkMsg('c1', serverTs: 1000));

      // 2. 退出 chat 页面
      c.read(activeChatRegistryProvider.notifier).unregister('c1');

      // 3. 退出后 push 到达:应增未读
      await c
          .read(conversationListProvider.notifier)
          .debugOnChatMessage(mkMsg('c1', serverTs: 2000));
      await c
          .read(conversationListProvider.notifier)
          .debugOnChatMessage(mkMsg('c1', serverTs: 3000));

      await Future<void>.delayed(const Duration(milliseconds: 100));

      final conv = await db.conversationsDao.findById('c1');
      expect(conv!.unreadCount, equals(2),
          reason: '退出 chat 后两条 push 应累加为 2');
    });

    test('多条并发 push 累加不丢(原子 increment)', () async {
      repo.nextResp = ConvListResp(conversations: []);
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 不注册活跃 chat:所有 push 都应增未读
      // 模拟 10 条 push 并发到达
      final notifier = c.read(conversationListProvider.notifier);
      await Future.wait(List.generate(10, (i) async {
        notifier.debugOnChatMessage(mkMsg('c1', serverTs: 1000 + i));
      }));

      await Future<void>.delayed(const Duration(milliseconds: 100));

      final conv = await db.conversationsDao.findById('c1');
      expect(conv!.unreadCount, equals(10),
          reason: '原子 incrementUnread 不应在并发下丢更新');
    });

    test('单条 push 应只触发一次 conversations Stream 重发 (缺陷 C-1)', () async {
      repo.nextResp = ConvListResp(conversations: []);
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      // 预置已有会话(带 name,避免 _resolvePeerName 走 RPC 路径)
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c1',
        userId: 42,
        type: ConversationType.PRIVATE,
        name: 'Alice',
        lastMessagePreview: 'old',
        lastUpdatedAt: 1000,
        unreadCount: 3,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 订阅 conversations 表级 watch,统计重发次数
      final emissions = <int>[];
      final sub = db.conversationsDao.watchAll('42').listen((_) {
        emissions.add(emissions.length);
      });
      addTearDown(sub.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final before = emissions.length;

      // 一条 push(非活跃 chat):元数据 + 未读合并为单条 UPDATE
      await c
          .read(conversationListProvider.notifier)
          .debugOnChatMessage(mkMsg('c1', serverTs: 5000));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(emissions.length, before + 1,
          reason: '一条 push 对 conversations 表只应写一次、Stream 重发一次');

      final conv = await db.conversationsDao.findById('c1');
      expect(conv!.unreadCount, equals(4), reason: '未读应原子累加 3→4');
      expect(conv.lastMessagePreview, equals('hi'));
    });
  });

  // ── 缺陷 C-4:页面投影 + item 级订阅 ─────────────────────────────────
  group('C-4 convListProjection 页面投影', () {
    ConversationModel m(String id, {int unread = 0, String preview = 'hi'}) =>
        ConversationModel(
          conversationId: id,
          userId: 42,
          type: ConversationType.PRIVATE,
          name: 'n-$id',
          lastMessagePreview: preview,
          lastUpdatedAt: 1000,
          unreadCount: unread,
        );

    test('内容相同的两次 state 应投影相等(含 hashCode)', () {
      // 列表 state 每次重发都是全新实例;ids 投影必须按内容判等。
      final a = convListProjection(ConvListLoaded(
        conversations: [m('c1'), m('c2')],
      ));
      final b = convListProjection(ConvListLoaded(
        conversations: [m('c1'), m('c2')],
      ));
      expect(identical(a, b), isFalse, reason: '前置:两次投影非同一实例');
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });

    test('顺序/增删变化应投影不等', () {
      final base = convListProjection(ConvListLoaded(
        conversations: [m('c1'), m('c2')],
      ));
      expect(
        base,
        isNot(equals(convListProjection(ConvListLoaded(
          conversations: [m('c2'), m('c1')],
        )))),
        reason: '顺序变化改变展示顺序,页面应 rebuild',
      );
      expect(
        base,
        isNot(equals(convListProjection(ConvListLoaded(
          conversations: [m('c1')],
        )))),
      );
      expect(
        base,
        isNot(equals(convListProjection(ConvListLoaded(
          conversations: [m('c1'), m('c2'), m('c3')],
        )))),
      );
    });

    test('单条内容变更(unread/preview)不改投影 —— 页面不 rebuild 的前提', () {
      final base = convListProjection(ConvListLoaded(
        conversations: [m('c1', unread: 0, preview: 'hi'), m('c2')],
      ));
      final after = convListProjection(ConvListLoaded(
        conversations: [m('c1', unread: 5, preview: '新消息'), m('c2')],
      ));
      expect(after, equals(base),
          reason: '未读/预览是 item 级订阅职责,不应拖动整页 rebuild');
      expect(after.hashCode, base.hashCode);
    });

    test('loading / error / loaded 三态投影互不相等', () {
      expect(
        convListProjection(const ConvListLoading()),
        isNot(equals(convListProjection(const ConvListLoaded(conversations: [])))),
      );
      expect(
        convListProjection(const ConvListLoading()),
        isNot(equals(convListProjection(const ConvListError(message: 'x')))),
      );
      expect(
        convListProjection(const ConvListError(message: 'x')),
        isNot(equals(convListProjection(const ConvListLoaded(conversations: [])))),
      );
    });
  });

  group('C-4 conversationByIdProvider item 级订阅', () {
    late AppDatabase db;
    late _FakeRepo repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = _FakeRepo();
    });

    tearDown(() async {
      await db.close();
    });

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        conversationRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
    }

    test('无关会话变更不通知,本会话变更通知一次(值相等判等)', () async {
      // 预置 c1/c2(buildContainer 前,首帧 Loaded 即含两者)
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c1', userId: 42, type: ConversationType.PRIVATE,
        name: 'Alice', lastMessagePreview: 'old', lastUpdatedAt: 1000,
        unreadCount: 0,
      ));
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'c2', userId: 42, type: ConversationType.PRIVATE,
        name: 'Bob', lastMessagePreview: 'old', lastUpdatedAt: 900,
        unreadCount: 0,
      ));

      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      var notified = 0;
      final sub = c.listen(conversationByIdProvider('c1'), (_, _) {
        notified++;
      });
      addTearDown(sub.close);

      // 无关会话 c2 变更 → 列表 state 重发 → family 重算但 c1 值 == → 不通知
      await db.conversationsDao.updateMetadata(
        conversationId: 'c2',
        lastMessagePreview: 'bob-new',
        lastMessageTs: 2000,
        lastUpdatedAt: 2000,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(notified, 0,
          reason: '无关会话内容变更不应通知 c1 的 item 级订阅者');

      // c1 内容变更 → ConversationModel 值变化 → 通知一次
      await db.conversationsDao.updateMetadata(
        conversationId: 'c1',
        lastMessagePreview: 'alice-new',
        lastMessageTs: 3000,
        lastUpdatedAt: 3000,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(notified, 1, reason: '本会话内容变更应通知恰好一次');

      final model = c.read(conversationByIdProvider('c1'));
      expect(model?.lastMessagePreview, 'alice-new');
    });

    test('会话不存在返回 null(已删除/加载未完成兜底)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(conversationListProvider);
      await _waitForLoaded(c);

      expect(c.read(conversationByIdProvider('ghost')), isNull);
    });
  });
}
