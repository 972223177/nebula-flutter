import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import '../../../core/services/grpc/fakes/fake_grpc_caller.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/generated/nebula/chat/chat.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';
import 'package:uuid/uuid.dart';

const testConvId = 'conv-chat-1';

// ── Fakes ─────────────────────────────────────────────────────────────────

class _FakeEngine extends FakeGrpcCaller {
  _FakeEngine();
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

class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 100;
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

class _FakeMessageRepository extends MessageRepository {
  _FakeMessageRepository() : super(codec: _FakeCodec());
  bool shouldThrow = false;
  bool callSend = false;

  /// 记录最后一次 send() 收到的 priority / clientMessageId，
  /// 用于断言 chat/send 链路正确透传服务端去重键与优先级（B1 回归）。
  RequestPriority? capturedPriority;
  String? capturedClientMessageId;

  /// 首屏同步(初始 pull, cursor==0)是否抛错，用于验证「同步失败非破坏性」。
  /// 抛错前延迟，确保 Drift watch 已先 emit 出 ChatLoaded（本地消息）。
  bool initialPullThrows = false;

  /// 是否返回分页历史（默认 false：pull 永远返回空，保留旧用例语义）。
  bool returnsHistory = false;

  /// 记录每次 pull 的 cursor，用于断言 loadMore 的 cursor 取值。
  final List<int> capturedCursors = [];

  @override
  Future<SendMessageResp> send({
    required String conversationId,
    required String content,
    required String clientMessageId,
    ChatContentType messageType = ChatContentType.TEXT,
    int? clientTs,
    int? targetUid,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.critical,
  }) async {
    callSend = true;
    capturedPriority = priority;
    capturedClientMessageId = clientMessageId;
    if (shouldThrow) throw Exception('发送失败');
    return SendMessageResp(
      msgId: Int64(200),
      serverTs: Int64(5000),
      seq: Int64(1),
    );
  }

  @override
  Future<PullMessagesResp> pull(
    String conversationId, {
    int cursor = 0,
    int limit = 50,
    required String direction,
    CancelToken? cancelToken,
  }) async {
    capturedCursors.add(cursor);
    // 首屏同步(cursor==0)抛错：延迟以确保本地消息已先 emit 为 ChatLoaded，
    // 验证失败后保留本地消息而非降级 ChatError。
    if (cursor == 0 && initialPullThrows) {
      await Future.delayed(const Duration(milliseconds: 100));
      throw Exception('pull 首屏失败');
    }
    // 历史分页(非首拉, cursor!=0)且开启失败开关时抛错（验证 loadMoreError）。
    if (cursor != 0 && shouldThrow) throw Exception('pull 失败');
    if (!returnsHistory) {
      return PullMessagesResp(messages: [], hasMore: false);
    }
    if (cursor == 0) {
      // 初始页：20 条（sortKey 1..20，DAO 落库后按 DESC 排序），仍有更多。
      return PullMessagesResp(
        messages: [for (int i = 1; i <= 20; i++) _mkMsg(i)],
        hasMore: true,
      );
    }
    // 历史页：更旧 20 条（sortKey < cursor），无更多。
    return PullMessagesResp(
      messages: [for (int i = cursor - 1; i >= cursor - 20; i--) _mkMsg(i)],
      hasMore: false,
    );
  }

  ChatMessage _mkMsg(int sortKey) => ChatMessage(
    conversationId: testConvId,
    senderUid: Int64(200),
    content: 'm-$sortKey',
    clientTs: Int64(sortKey),
    serverTs: Int64(sortKey),
    messageType: ChatContentType.TEXT,
  );
}

/// Fake ConversationListNotifier：拦截 reportRead 调用，不依赖真实 push 基础设施。
class _FakeConversationListNotifier extends ConversationListNotifier {
  final List<String> reportReadCalls = [];

  @override
  ConversationListState build() {
    ref.onDispose(() {});
    return const ConvListLoaded(conversations: []);
  }

  @override
  Future<void> reportRead(String conversationId) async {
    reportReadCalls.add(conversationId);
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────

Future<ChatLoaded> _waitForLoaded(
  ProviderContainer container, {
  int maxIterations = 30,
}) async {
  for (int i = 0; i < maxIterations; i++) {
    final s = container.read(chatNotifierProvider(testConvId));
    if (s is ChatLoaded) return s;
    if (s is ChatError) fail('build 不应产生 ChatError: ${s.message}');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('ChatNotifier 在 ${maxIterations * 25}ms 内未到 ChatLoaded');
}

/// 等待条件变为 true（轮询驱动异步事件，如 notifier 内部 microtask 完成）。
Future<void> _waitUntil(
  bool Function() condition, {
  int maxIterations = 40,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (int i = 0; i < maxIterations; i++) {
    if (condition()) return;
    await Future<void>.delayed(step);
  }
  fail('condition 在 ${maxIterations * step.inMilliseconds}ms 内未满足');
}

/// 等待消息数达到 [count]（分页加载后 Stream 异步推 state）。
Future<ChatLoaded> _waitForMessageCount(
  ProviderContainer container,
  int count, {
  int maxIterations = 40,
}) async {
  for (int i = 0; i < maxIterations; i++) {
    final s = container.read(chatNotifierProvider(testConvId));
    if (s is ChatLoaded && s.messages.length >= count) return s;
    if (s is ChatError) fail('不应产生 ChatError: ${s.message}');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('消息数未在 ${(maxIterations * 25)}ms 内达到 $count');
}

// ── Tests ─────────────────────────────────────────────────────────────────

void main() {
  group('ChatNotifier SSOT', () {
    late AppDatabase db;
    late _FakeMessageRepository repo;
    late _FakeConversationListNotifier fakeConvListNotifier;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = _FakeMessageRepository();
      fakeConvListNotifier = _FakeConversationListNotifier();
    });

    tearDown(() async {
      await db.close();
    });

    ProviderContainer buildContainer() {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          messageRepositoryProvider.overrideWithValue(repo),
          tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
          // 用 fake 拦截 reportRead 调用，不触发真实 ConversationListNotifier
          conversationListProvider.overrideWith(() => fakeConvListNotifier),
          // P0:用 fake engine 的无 isolate broadcast stream 替代真实 push 流
          grpcCodecProvider.overrideWithValue(_FakeCodec()),
        ],
      );
      // autoDispose 需要至少一个 listener 保持 notifier 存活
      container.listen(chatNotifierProvider(testConvId), (_, _) {});
      return container;
    }

    test('build 初始状态 应返回 ChatLoading', () {
      final c = buildContainer();
      final s = c.read(chatNotifierProvider(testConvId));
      expect(s, isA<ChatLoading>());
      c.dispose();
    });

    test('build 完成后 stream 第一帧 应返回 ChatLoaded(空消息)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      // 触发 build
      c.read(chatNotifierProvider(testConvId));
      final loaded = await _waitForLoaded(c);
      expect(loaded.messages, isEmpty);
    });

    test('dao.upsert 后 stream 推 state 应反映新消息', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      // 直接写库,Stream 推 state
      await db.messagesDao.upsert(
        const MessageModel(
          localId: 'm1',
          conversationId: testConvId,
          senderUid: 200,
          content: 'hello',
          status: MessageStatus.delivered,
          clientTs: 1000,
          serverTs: 1000,
        ),
      );

      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
        if (s.messages.isNotEmpty) {
          expect(s.messages.first.content, equals('hello'));
          return;
        }
      }
      fail('dao.upsert 后 stream 推 state 未在 500ms 内反映');
    });

    test('sendMessage 成功:dao.upsert 流转 SENDING → SENT', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      await c.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');
      expect(repo.callSend, isTrue);

      // 等 stream 推送到 state 反映 SENT
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
        if (s.messages.isNotEmpty &&
            s.messages.first.status == MessageStatus.sent) {
          expect(s.messages.first.content, equals('你好'));
          expect(s.messages.first.msgId, equals(200));
          expect(s.messages.first.serverTs, equals(5000));
          expect(s.messages.first.seq, equals(1));
          return;
        }
      }
      fail('sendMessage SENT 未在 750ms 内反映到 state');
    });

    test('sendMessage 失败:dao.upsert 流转 SENDING → FAILED', () async {
      repo.shouldThrow = true;
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      await c.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
        if (s.messages.isNotEmpty &&
            s.messages.first.status == MessageStatus.failed) {
          expect(s.messages.length, equals(1));
          return;
        }
      }
      fail('sendMessage FAILED 未在 750ms 内反映到 state');
    });

    test('其他会话写库导致本会话查询重发 内容未变 应短路跳过 state(B1)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      // 写一条本会话消息
      await db.messagesDao.upsert(
        const MessageModel(
          localId: 'm1',
          conversationId: testConvId,
          senderUid: 200,
          content: 'hello',
          status: MessageStatus.delivered,
          clientTs: 1000,
          serverTs: 1000,
        ),
      );
      ChatLoaded? s0;
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
        if (s.messages.isNotEmpty) {
          s0 = s;
          break;
        }
      }
      expect(s0, isNotNull, reason: '本会话消息应已反映到 state');

      // 其他会话写库 → Drift 对本会话 watchByConversation 重发(内容相同)
      await db.messagesDao.upsert(
        const MessageModel(
          localId: 'other-1',
          conversationId: 'conv-other',
          senderUid: 200,
          content: 'from other',
          status: MessageStatus.delivered,
          clientTs: 2000,
          serverTs: 2000,
        ),
      );
      // 等待可能的重发
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final s1 = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      // 内容未变 → 短路跳过 state=,B1:单条消息不应触发整列表重建
      expect(
        identical(s0, s1),
        isTrue,
        reason: '其他会话写库导致的本会话查询重发,内容未变应被短路跳过 state',
      );
      expect(s1.messages.length, equals(1));
    });

    test('sendMessage 空字符串 应静默丢弃(不调 repo 不写 db)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      repo.callSend = false; // 重置(以防 setUp 遗留)
      await c
          .read(chatNotifierProvider(testConvId).notifier)
          .sendMessage('   ');
      // 不调 repo,不写 db
      expect(repo.callSend, isFalse);
      final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(s.messages, isEmpty);
    });

    // ── B1 回归 ─────────────────────────────────────────────────────────
    // B1: chat/send 必须向 repo.send 透传 clientMessageId（服务端 SETNX 去重键）
    // + priority=critical。离线缓冲的消息在重连后由 Caller 重发，
    // 重复发送不会生成两条消息（去重由服务端保证，非客户端 idempotent 标志）。
    test('B1 sendMessage 应向 repo.send 透传 clientMessageId + priority=critical', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      repo.callSend = false;
      repo.capturedPriority = null;
      repo.capturedClientMessageId = null;
      await c
          .read(chatNotifierProvider(testConvId).notifier)
          .sendMessage('hello');
      await _waitUntil(() => repo.callSend);

      expect(repo.callSend, isTrue);
      expect(repo.capturedClientMessageId, isNotNull,
          reason: 'chat/send 必须透传 clientMessageId，服务端据此 SETNX 去重');
      expect(repo.capturedClientMessageId, isNotEmpty,
          reason: 'clientMessageId 应为非空 UUID，否则去重键无效');
      expect(repo.capturedPriority, equals(RequestPriority.critical),
          reason: 'chat/send 是用户感知操作，必须 critical 优先级');
    });

    // ── B2 回归 ─────────────────────────────────────────────────────────
    // B2: retryMessage 必须生成新的 localId，否则服务端 SETNX dedupe 会拒。
    test('B2 retryMessage 失败重试 应生成新 localId 并删除旧记录', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final notifier = c.read(chatNotifierProvider(testConvId).notifier);

      // 模拟"用户先发消息，服务端 ack 丢失"场景：直接写一条 status=failed 的消息
      // （sendMessage 成功后会变成 sent，B2 修复会跳过）
      final oldLocalId = const Uuid().v4();
      await db.messagesDao.upsert(MessageModel(
        localId: oldLocalId,
        conversationId: testConvId,
        senderUid: 0,
        content: 'first',
        messageType: 'TEXT',
        status: MessageStatus.failed,
        clientTs: serverClock.nowMs(),
      ));

      // 触发重试
      repo.callSend = false;
      repo.capturedClientMessageId = null;
      await notifier.retryMessage(oldLocalId);
      await _waitUntil(() => repo.callSend);

      final newLocalId = repo.capturedClientMessageId;
      expect(newLocalId, isNotNull);
      expect(newLocalId, isNot(equals(oldLocalId)),
          reason: 'B2 修复：retry 必须生成新 localId 绕过 SETNX dedupe');

      // 旧 localId 记录应已被删除
      final oldMsg = await db.messagesDao.findByClientId(oldLocalId);
      expect(oldMsg, isNull, reason: '旧 localId 记录应被 deleteById 清除');

      // 新 localId 记录应已存在
      final newMsg = await db.messagesDao.findByClientId(newLocalId!);
      expect(newMsg, isNotNull);
      expect(newMsg!.content, equals('first'));
      // FakeMessageRepository 返回成功，_sendModel 完成后 status 流转为 sent
      expect(newMsg.status, equals(MessageStatus.sent),
          reason: '新 localId 走完整 SENDING → SENT 流转，证明 retry 真的重发了');
    });

    test('B2 retryMessage 已 sent/delivered/read 状态 应跳过重试', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final notifier = c.read(chatNotifierProvider(testConvId).notifier);

      // 已发送消息：直接 dao.upsert 模拟"ack 收到"的状态
      final sentLocalId = const Uuid().v4();
      await db.messagesDao.upsert(MessageModel(
        localId: sentLocalId,
        conversationId: testConvId,
        senderUid: 0,
        content: 'ok',
        messageType: 'TEXT',
        status: MessageStatus.sent,
        clientTs: serverClock.nowMs(),
      ));

      repo.callSend = false;
      await notifier.retryMessage(sentLocalId);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(repo.callSend, isFalse,
          reason: '已 sent 状态的消息不应触发重试');
    });

    test('loadMore hasMore=false 应不追加消息', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      // 先发一条
      await c
          .read(chatNotifierProvider(testConvId).notifier)
          .sendMessage('first');
      // 等 stream 推
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
        if (s.messages.isNotEmpty) break;
      }
      final before = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(before.messages.length, equals(1));
      expect(before.hasMore, isFalse);

      // loadMore(hasMore=false) 应不动
      await c.read(chatNotifierProvider(testConvId).notifier).loadMore();
      final after = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(after.messages.length, equals(1));
    });

    test('loadMore 分页：以最旧消息为 cursor 追加历史，hasMore=false', () async {
      repo.returnsHistory = true;
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      // 等初始 sync 写入 20 条
      await _waitForMessageCount(c, 20);
      final loaded = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(loaded.hasMore, isTrue);
      // DAO 排序 sortKey DESC：messages[0] 最新(20)、messages.last 最旧(1)
      expect(loaded.messages.first.sortKey, equals(20));
      expect(loaded.messages.last.sortKey, equals(1));

      // 触发分页
      await c.read(chatNotifierProvider(testConvId).notifier).loadMore();
      await _waitForMessageCount(c, 40);

      final after = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(after.messages.length, equals(40));
      expect(after.hasMore, isFalse);
      // 验证 cursor 用的是最旧消息(1)而非最新(20)——回归守卫
      expect(repo.capturedCursors, containsAllInOrder([0, 1]));
      // 排序仍保持 DESC：最旧应在末尾(-19)
      expect(after.messages.last.sortKey, equals(-19));
    });

    test('loadMore 分页：pull 失败应置 loadMoreError 且保留原消息', () async {
      repo.returnsHistory = true;
      repo.shouldThrow = true;
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForMessageCount(c, 20);
      final before = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(before.hasMore, isTrue);
      expect(before.isLoadingMore, isFalse);

      await c.read(chatNotifierProvider(testConvId).notifier).loadMore();
      // 等错误态落定
      ChatLoaded? errored;
      for (int i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId));
        if (s is ChatLoaded && s.loadMoreError != null) {
          errored = s;
          break;
        }
      }
      expect(errored, isNotNull, reason: 'loadMore 失败应置 loadMoreError');
      expect(errored!.messages.length, equals(20), reason: '原消息应保留');
      expect(errored.hasMore, isTrue, reason: 'hasMore 保留以便重试');
      expect(errored.isLoadingMore, isFalse);
      // cursor 仍需取最旧消息(1)，不因失败而改变
      expect(repo.capturedCursors, containsAllInOrder([0, 1]));
    });

    test('首屏同步失败 应保留本地消息并置 syncError（非破坏性）', () async {
      repo.initialPullThrows = true;
      final c = buildContainer();
      addTearDown(c.dispose);
      // 预置一条本地消息，使 ChatLoaded 已有内容（验证不被整页错误清空）。
      await db.messagesDao.upsert(
        const MessageModel(
          localId: 'local-1',
          conversationId: testConvId,
          senderUid: 200,
          content: '本地缓存消息',
          status: MessageStatus.delivered,
          clientTs: 1000,
          serverTs: 1000,
        ),
      );
      c.read(chatNotifierProvider(testConvId));

      // 等待进入 ChatLoaded 且 syncError 被记录（首屏 pull 抛错）。
      ChatLoaded? failed;
      for (int i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId));
        if (s is ChatLoaded && s.syncError != null) {
          failed = s;
          break;
        }
        if (s is ChatError) fail('同步失败不应降级为整页 ChatError: ${s.message}');
      }
      expect(failed, isNotNull, reason: '同步失败应记录 syncError');
      expect(failed!.messages, isNotEmpty, reason: '应保留本地消息');
      expect(failed.messages.first.content, equals('本地缓存消息'));
      expect(failed.syncError, isNotNull);
    });

    test('retrySync 成功 应清除 syncError 并加载服务端消息', () async {
      repo.initialPullThrows = true;
      final c = buildContainer();
      addTearDown(c.dispose);
      await db.messagesDao.upsert(
        const MessageModel(
          localId: 'local-1',
          conversationId: testConvId,
          senderUid: 200,
          content: '本地缓存消息',
          status: MessageStatus.delivered,
          clientTs: 1000,
          serverTs: 1000,
        ),
      );
      c.read(chatNotifierProvider(testConvId));

      // 等到 syncError 出现
      bool sawError = false;
      for (int i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId));
        if (s is ChatLoaded && s.syncError != null) {
          sawError = true;
          break;
        }
      }
      expect(sawError, isTrue);

      // 恢复服务端可用，触发重试
      repo.initialPullThrows = false;
      repo.returnsHistory = true;
      c.read(chatNotifierProvider(testConvId).notifier).retrySync();

      // 等待 syncError 清除且服务端消息到位（首屏 20 条）
      ChatLoaded? recovered;
      for (int i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(chatNotifierProvider(testConvId));
        if (s is ChatLoaded && s.syncError == null && s.messages.length >= 20) {
          recovered = s;
          break;
        }
      }
      expect(recovered, isNotNull, reason: '重试后应清除 syncError 并拉到消息');
      expect(recovered!.syncError, isNull);
      expect(recovered.messages.length, greaterThanOrEqualTo(20));
    });

    test('sendMessage 成功后 conversations 表元数据应更新', () async {
      // 预置 conversations 行(模拟"进入 chat 前的会话元数据")
      await db.conversationsDao.upsert(
        const ConversationModel(
          conversationId: testConvId,
          userId: 100,
          type: ConversationType.PRIVATE,
          name: 'Alice',
          lastMessagePreview: '旧消息',
          lastMessageTs: 500,
          lastUpdatedAt: 500,
          unreadCount: 0,
        ),
      );

      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      // sendMessage → 应触发 ConversationTouchpoint 更新元数据
      await c
          .read(chatNotifierProvider(testConvId).notifier)
          .sendMessage('新消息');

      // 等 touchpoint 异步完成 + stream 推送
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final conv = await db.conversationsDao.findById(testConvId);
      expect(conv, isNotNull);
      expect(
        conv!.lastMessagePreview,
        equals('新消息'),
        reason: 'sendMessage 后会话预览应更新为新内容',
      );
      expect(
        conv.lastMessageTs,
        greaterThan(500),
        reason: 'sendMessage 后 lastMessageTs 应推进',
      );
      expect(
        conv.unreadCount,
        equals(0),
        reason: '活跃 chat 期间 unreadCount 不应被错误累加',
      );
    });

    group('已读上报（进入/退出委托 ConversationListNotifier）', () {
      test('进入会话后应调用 ConversationListNotifier.reportRead', () async {
        final c = buildContainer();
        addTearDown(c.dispose);
        c.read(chatNotifierProvider(testConvId));
        await _waitForLoaded(c);

        // reportRead 由 Future.microtask 异步调用，等待执行完成
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(
          fakeConvListNotifier.reportReadCalls,
          equals([testConvId]),
          reason: 'ChatNotifier 进入会话后应委派 reportRead',
        );
      });

      test('退出会话后应再次调用 ConversationListNotifier.reportRead', () async {
        final c = buildContainer();
        c.read(chatNotifierProvider(testConvId));
        await _waitForLoaded(c);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        // 确认初始进入已触发一次
        expect(fakeConvListNotifier.reportReadCalls.length, equals(1));

        // 退出会话（dispose 触发 ref.onDispose）
        c.dispose();
        // onDispose 内的 reportRead 在延迟 microtask 中执行，等待其完成再断言
        await Future<void>.delayed(Duration.zero);
        expect(
          fakeConvListNotifier.reportReadCalls,
          equals([testConvId, testConvId]),
          reason: 'ChatNotifier 退出会话时应再次委派 reportRead',
        );
      });
    });
  });
}
