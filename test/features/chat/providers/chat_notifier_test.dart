import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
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

const testConvId = 'conv-chat-1';

// ── Fakes ─────────────────────────────────────────────────────────────────

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super(getToken: () => null);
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

  @override
  Future<SendMessageResp> send({
    required String conversationId,
    required String content,
    required String clientMessageId,
    ChatContentType messageType = ChatContentType.TEXT,
    int? clientTs,
    int? targetUid,
    CancelToken? cancelToken,
  }) async {
    callSend = true;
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
    return PullMessagesResp(messages: [], hasMore: false);
  }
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
      final container = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        messageRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        // 用 fake 拦截 reportRead 调用，不触发真实 ConversationListNotifier
        conversationListProvider.overrideWith(() => fakeConvListNotifier),
        // P0:用 fake engine 的无 isolate broadcast stream 替代真实 push 流
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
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
      await db.messagesDao.upsert(MessageModel(
        localId: 'm1',
        conversationId: testConvId,
        senderUid: 200,
        content: 'hello',
        status: MessageStatus.delivered,
        clientTs: 1000,
        serverTs: 1000,
      ));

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
        if (s.messages.isNotEmpty && s.messages.first.status == MessageStatus.sent) {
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
        if (s.messages.isNotEmpty && s.messages.first.status == MessageStatus.failed) {
          expect(s.messages.length, equals(1));
          return;
        }
      }
      fail('sendMessage FAILED 未在 750ms 内反映到 state');
    });

    test('sendMessage 空字符串 应静默丢弃(不调 repo 不写 db)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      repo.callSend = false; // 重置(以防 setUp 遗留)
      await c.read(chatNotifierProvider(testConvId).notifier).sendMessage('   ');
      // 不调 repo,不写 db
      expect(repo.callSend, isFalse);
      final s = c.read(chatNotifierProvider(testConvId)) as ChatLoaded;
      expect(s.messages, isEmpty);
    });

    test('loadMore hasMore=false 应不追加消息', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(chatNotifierProvider(testConvId));
      await _waitForLoaded(c);

      // 先发一条
      await c.read(chatNotifierProvider(testConvId).notifier).sendMessage('first');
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

    test('sendMessage 成功后 conversations 表元数据应更新', () async {
      // 预置 conversations 行(模拟"进入 chat 前的会话元数据")
      await db.conversationsDao.upsert(
        ConversationModel(
          conversationId: testConvId,
          userId: 100,
          type: 'single',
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
      await c.read(chatNotifierProvider(testConvId).notifier).sendMessage('新消息');

      // 等 touchpoint 异步完成 + stream 推送
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final conv = await db.conversationsDao.findById(testConvId);
      expect(conv, isNotNull);
      expect(conv!.lastMessagePreview, equals('新消息'),
          reason: 'sendMessage 后会话预览应更新为新内容');
      expect(conv.lastMessageTs, greaterThan(500),
          reason: 'sendMessage 后 lastMessageTs 应推进');
      expect(conv.unreadCount, equals(0),
          reason: '活跃 chat 期间 unreadCount 不应被错误累加');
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
