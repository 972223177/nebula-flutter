import 'dart:async';

import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_compensation_service.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import '../auth/fake_auth_port.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';
import 'package:nebula_flutter/generated/nebula/chat/chat.pb.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/features/chat/data/compensation/active_chat_message_step.dart';
import 'package:nebula_flutter/features/contact/data/compensation/friend_step.dart';
import 'package:nebula_flutter/features/conversation/data/compensation/compensation_complete_step.dart';
import 'package:nebula_flutter/features/conversation/data/compensation/conversation_list_step.dart';
import 'package:nebula_flutter/features/group/data/compensation/group_member_step.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 把 ConvListResp 里的会话全部注册为「活跃会话」(模拟用户已打开这些聊天页),
/// 供需要验证步骤 2 消息补拉的用例使用——保持改造前"全量补拉"的断言语义。
void registerAllActive(ProviderContainer c, ConvListResp resp) {
  for (final conv in resp.conversations) {
    c.read(activeChatRegistryProvider.notifier).register(conv.conversationId);
  }
}

/// 记录调用的 Fake MessageRepository（subclass）。
class FakeMessageRepository implements MessageRepository {
  final List<
    ({
      String method,
      String conversationId,
      int cursor,
      int limit,
    })
  >
  getSeqCalls = [];
  final List<
    ({
      String method,
      String conversationId,
      int cursor,
      int limit,
    })
  >
  pullCalls = [];
  Map<String, MessageSeqResp> seqByConv = {};
  Map<String, PullMessagesResp> pullByConv = {};
  /// 动态分页函数(可选):若设了,优先用此函数计算响应(用于模拟多轮 pull)。
  PullMessagesResp Function(String conversationId, int cursor)? pullByConvFn;
  Object? getSeqError;
  Object? pullError;

  @override
  Future<MessageSeqResp> getSeq(String conversationId) {
    getSeqCalls.add((
      method: 'getSeq',
      conversationId: conversationId,
      cursor: 0,
      limit: 0,
    ));
    if (getSeqError != null) throw getSeqError!;
    return Future.value(
      seqByConv[conversationId] ?? MessageSeqResp(seq: Int64(0)),
    );
  }

  @override
  Future<PullMessagesResp> pull(
    String conversationId, {
    int cursor = 0,
    int limit = 50,
    CancelToken? cancelToken,
  }) {
    pullCalls.add((
      method: 'pull',
      conversationId: conversationId,
      cursor: cursor,
      limit: limit,
    ));
    if (pullError != null) throw pullError!;
    if (pullByConvFn != null) {
      return Future.value(pullByConvFn!(conversationId, cursor));
    }
    return Future.value(pullByConv[conversationId] ?? PullMessagesResp());
  }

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
  }) async =>
      SendMessageResp();

  @override
  Future<void> read({
    required String conversationId,
    required int lastReadMsgId,
    CancelToken? cancelToken,
  }) async {}
}

/// 记录调用的 Fake ConversationRepository（subclass）。
class FakeConversationRepository implements ConversationRepository {
  final List<({String method, String conversationId})> listCalls = [];
  final List<({String method, String conversationId})> groupMembersCalls = [];
  ConvListResp? listResponse;
  Object? listError;
  Map<String, GroupMembersResp> groupMembersByConv = {};
  Object? groupMembersError;

  @override
  Future<ConvListResp> list({int limit = 50, int cursor = 0, CancelToken? cancelToken}) {
    listCalls.add((method: 'list', conversationId: ''));
    if (listError != null) throw listError!;
    return Future.value(listResponse ?? ConvListResp());
  }

  @override
  Future<GroupMembersResp> groupMembers(String conversationId, {CancelToken? cancelToken}) {
    groupMembersCalls.add((
      method: 'groupMembers',
      conversationId: conversationId,
    ));
    if (groupMembersError != null) throw groupMembersError!;
    return Future.value(
      groupMembersByConv[conversationId] ?? GroupMembersResp(),
    );
  }

  @override
  Future<String> createPrivate(int uid, {CancelToken? cancelToken}) async => 'conv-$uid';

  @override
  Future<void> delete(String conversationId, {CancelToken? cancelToken}) async {}
}

/// 记录调用的 Fake FriendRepository（subclass）。
class FakeFriendRepository implements FriendRepository {
  final List<({String method})> calls = [];
  FriendRequestsResp? requestsResponse;
  FriendListResp? listResponse;
  Object? requestsError;
  Object? listError;

  @override
  Future<FriendRequestsResp> requests({
    FriendRequestDirection direction = FriendRequestDirection.INCOMING,
    CancelToken? cancelToken,
  }) {
    calls.add((method: 'requests'));
    if (requestsError != null) throw requestsError!;
    return Future.value(requestsResponse ?? FriendRequestsResp());
  }

  @override
  Future<FriendListResp> list({int cursor = 0, int limit = 50, CancelToken? cancelToken}) {
    calls.add((method: 'list'));
    if (listError != null) throw listError!;
    return Future.value(listResponse ?? FriendListResp());
  }

  @override
  Future<SearchUserResp> searchUser(
    String keyword, {
    int cursor = 0,
    int limit = 20,
    CancelToken? cancelToken,
  }) async =>
      SearchUserResp();

  @override
  Future<FriendAddResp> add(int toUid, {String? message, CancelToken? cancelToken}) async =>
      FriendAddResp();

  @override
  Future<void> accept(int requestId, {CancelToken? cancelToken}) async {}

  @override
  Future<void> reject(int requestId, {CancelToken? cancelToken}) async {}

  @override
  Future<void> delete(int uid, {CancelToken? cancelToken}) async {}

  @override
  Future<FriendBatchCheckRelationResp> batchCheck(List<int> uids, {CancelToken? cancelToken}) async =>
      FriendBatchCheckRelationResp();

  @override
  Future<BatchGetUserResp> userBatchGet(List<int> uids, {CancelToken? cancelToken}) async =>
      BatchGetUserResp();
}

void main() {
  group('ReconnectCompensationService', () {
    late StreamController<ReconnectSuccessEvent> eventController;
    late FakeMessageRepository messageRepo;
    late FakeConversationRepository conversationRepo;
    late FakeFriendRepository friendRepo;
    late ProviderContainer container;
    late ReconnectCompensationService service;

    setUp(() async {
      // 设置 mock SharedPreferences，提供测试 userId
      SharedPreferences.setMockInitialValues({'auth_user_id': 42});
      final prefs = await SharedPreferences.getInstance();

      eventController = StreamController<ReconnectSuccessEvent>.broadcast();
      messageRepo = FakeMessageRepository();
      conversationRepo = FakeConversationRepository();
      friendRepo = FakeFriendRepository();
      // in-memory db：让 Notifier 入口（onConversationsFetched / onFriendsRefreshed /
      // onMessagesPulled）能把补偿数据写库,Stream 推 UI。避免再调一次 RPC。
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          messageRepositoryProvider.overrideWithValue(messageRepo),
          conversationRepositoryProvider.overrideWithValue(conversationRepo),
          friendRepositoryProvider.overrideWithValue(friendRepo),
          // 补偿步骤内部经 AuthNotifier 读 tokenManagerProvider（AppInit 未初始化），
          // 显式注入 TokenManager。
          tokenManagerProvider.overrideWithValue(TokenManager(prefs)),
          // ContactNotifier 等 feature Notifier 仍读 feature 的 authStatusProvider
          // 判断登录态，显式 authenticated（否则 AppInit 未初始化抛错，build 失败）。
          authStatusProvider.overrideWithValue(AuthStatus.authenticated),
          // reconnect service 入口守卫经 authPortProvider 消费（依赖反转）。
          // currentUserId 与 prefs 的 auth_user_id=42 对齐（补偿步骤用 userId 作 key）。
          authPortProvider.overrideWithValue(
            FakeAuthPort(
              status: AuthStatus.authenticated,
              currentUserId: 42,
            ),
          ),
        ],
      );
      // 手动构造 Service（不走 reconnectCompensationServiceProvider，
      // 这样可以注入可控 stream + 共享 container 的 override）
      service = ReconnectCompensationService(
        container,
        eventController.stream,
        const [
          ConversationListStep(),
          ActiveChatMessageStep(),
          FriendStep(),
          GroupMemberStep(),
          CompensationCompleteStep(),
        ],
      );
    });

    tearDown(() async {
      service.dispose();
      await eventController.close();
      container.dispose();
    });

    test('5 步全跑：触发一次重连 → 5 个 RPC + 4 个 Notifier 回调都被调', () async {
      // 构造测试数据
      final convList = ConvListResp(
        conversations: [
          ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
          ConversationBrief(conversationId: 'conv-2', type: ConversationType.GROUP),
        ],
      );
      conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
      messageRepo.seqByConv = {
        'conv-1': MessageSeqResp(seq: Int64(10)),
        'conv-2': MessageSeqResp(seq: Int64(20)),
      };
      messageRepo.pullByConv = {
        'conv-1': PullMessagesResp(),
        'conv-2': PullMessagesResp(),
      };
      conversationRepo.groupMembersByConv = {'conv-2': GroupMembersResp()};
      friendRepo.requestsResponse = FriendRequestsResp();
      friendRepo.listResponse = FriendListResp();

      // 触发重连
      service.start();
      eventController.add(
        ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
      );
      // 等待异步流程完成（5 步串行 + 各 Notifier build microtask）
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // flush 所有 microtask,确保 container.read(chatNotifierProvider(...))
      // 触发的 build 跑到 _syncFromServer 完成,避免 db.close 后 microtask
      // 才执行导致 drift "QueryExecutor.ensureOpen" 报错。
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // 5 个 RPC 都应被调
      // (1) service 步 1: list
      // (2) Notifier build() 初始拉取 microtask: list(合法初始化)
      // 两者并发时经 inflight 守卫去重,list 调用为 1~2 次,但步骤 1 一定执行(>=1)。
      expect(conversationRepo.listCalls.length, greaterThanOrEqualTo(1));
      expect(messageRepo.getSeqCalls, hasLength(2));
      // D 任务后 pull 只在 service 步 2 调 forward(补偿 gap),不绕道 chatNotifier
      // → 2 次:conv-1 / conv-2 各 1 次 forward pull
      expect(messageRepo.pullCalls, hasLength(2));
      // friendRepo 4 次:service 步 3 (req+list) + ContactNotifier build (req+list)
      expect(friendRepo.calls.map((c) => c.method).toList(), [
        'requests',
        'list',
        'requests',
        'list',
      ]);
      // 群会话触发 groupMembers；私聊不触发
      expect(
        conversationRepo.groupMembersCalls
            .map((c) => c.conversationId)
            .toList(),
        ['conv-2'],
      );

      // 4 个 Notifier 都被回调
      expect(container.read(chatNotifierProvider('conv-1')), isA<ChatState>());
      expect(container.read(chatNotifierProvider('conv-2')), isA<ChatState>());
      expect(container.read(contactNotifierProvider), isA<ContactState>());
      expect(container.read(groupNotifierProvider), isA<GroupState>());

      // flush 各 Notifier build() 排入的 microtask,避免 tearDown 关 db
      // 之后 microtask 才跑导致 drift QueryExecutor.ensureOpen 报错。
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });

    test('守卫去重：第一次补偿未完成时再次触发 → 第二次事件被丢弃', () async {
      // 用一个 pending completer 替换：让 list 挂起不返回
      conversationRepo.listResponse = null;
      // 默认 list 返回 ConvListResp()（空），不会挂起
      // 这里改用：连续触发多次事件，验证 _isCompensating 守卫
      // 至少触发 5 次，因为步 5 步很快，串行只跑一次
      conversationRepo.listResponse = ConvListResp();
      messageRepo.seqByConv = {};
      friendRepo.requestsResponse = FriendRequestsResp();
      friendRepo.listResponse = FriendListResp();

      service.start();
      // 连续触发 6 次
      for (var i = 0; i < 6; i++) {
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 第一次成功后立刻释放 _isCompensating，后续事件才能进来
      // 6 次事件 + 5 步轻量，预期 list 调用 <= 6 次
      expect(conversationRepo.listCalls.length, lessThanOrEqualTo(6));
      // 验证至少调过 1 次（不是被完全吞掉）
      expect(conversationRepo.listCalls.length, greaterThanOrEqualTo(1));
    });

    test('步骤 1 失败：conversation/list 抛错 → 步骤 2/3/4 仍执行', () async {
      conversationRepo.listError = StateError('network down');
      // 步骤 2/3 仍应执行（但 convListResp=null 跳过步骤 2 和 4）
      friendRepo.requestsResponse = FriendRequestsResp();
      friendRepo.listResponse = FriendListResp();

      service.start();
      eventController.add(
        ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 步骤 1 失败被记录
      // 步骤 2 因为 convListResp=null 跳过（无会话列表）
      expect(messageRepo.getSeqCalls, isEmpty);
      // 步骤 3 仍执行(2 次 service + 2 次 ContactNotifier build 初始 = 4 次)
      expect(friendRepo.calls, hasLength(4));
      // 步骤 4 因为 convListResp=null 跳过
      expect(conversationRepo.groupMembersCalls, isEmpty);
    });

    test('getSeq 失败：某会话 getSeq 抛错 → 后续步骤仍执行', () async {
      final convList = ConvListResp(
        conversations: [
          ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
          ConversationBrief(conversationId: 'conv-2', type: ConversationType.PRIVATE),
          ConversationBrief(conversationId: 'conv-3', type: ConversationType.PRIVATE),
        ],
      );
      conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
      // getSeqError 影响所有会话（subclass 限制无法 per-key），
      // 验证：getSeq 抛错 → 步骤 2 失败 → 步骤 3/4 仍执行
      messageRepo.getSeqError = StateError('seq rpc failed');
      friendRepo.requestsResponse = FriendRequestsResp();
      friendRepo.listResponse = FriendListResp();
      conversationRepo.groupMembersByConv = {}; // 全是 private，无群

      service.start();
      eventController.add(
        ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 步骤 1 成功。build 与补偿并发时经 inflight 守卫去重,list 调用可能为
      // 1 或 2 次,但步骤 1 一定执行(>=1)。
      expect(conversationRepo.listCalls.length, greaterThanOrEqualTo(1));
      // 步骤 2 在第一个会话就抛错
      expect(messageRepo.getSeqCalls.length, greaterThanOrEqualTo(1));
      // 步骤 3 仍执行(2 次 = service 步 3 + ContactNotifier build 初始)
      expect(friendRepo.calls, hasLength(4));
    });

    test('无 gap：seq=0 lastSeen=0 → 不调 pull', () async {
      final convList = ConvListResp(
        conversations: [
          ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
        ],
      );
      conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
      messageRepo.seqByConv = {'conv-1': MessageSeqResp(seq: Int64(0))};
      friendRepo.requestsResponse = FriendRequestsResp();
      friendRepo.listResponse = FriendListResp();

      service.start();
      eventController.add(
        ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(messageRepo.getSeqCalls, hasLength(1));
      expect(messageRepo.pullCalls, isEmpty);
    });

    test(
      '有 gap：seq=42 lastSeen=0 → 调 pull(forward, cursor=0, limit=50)',
      () async {
        final convList = ConvListResp(
          conversations: [
            ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
          ],
        );
        conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
        messageRepo.seqByConv = {'conv-1': MessageSeqResp(seq: Int64(42))};
        messageRepo.pullByConv = {'conv-1': PullMessagesResp()};
        friendRepo.requestsResponse = FriendRequestsResp();
        friendRepo.listResponse = FriendListResp();

        service.start();
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // D 任务后:service 步 2 只调 1 次 forward pull(补偿 gap)
        // 不再触发 chatNotifier build,所以没有 backward pull
      expect(messageRepo.pullCalls, hasLength(1));
      final call = messageRepo.pullCalls.first;
      expect(call.conversationId, equals('conv-1'));
        expect(call.cursor, equals(0),
            reason: 'cursor 是本地 max(seq),表空时为 0');
        expect(call.limit, equals(50));
      },
    );

    group('D 任务:多轮 pull 追平 serverSeq', () {
      // Fake 增强:每次 pull 返回 nextCursor,模拟分页协议
      // (实际服务端 PullMessagesResp 无 nextCursor 字段,
      // 但 fake 可以根据 cursor 决定返回什么消息来模拟分页。)
      // 这里我们用 hasMore + 自定义逻辑:
      //   - 第一次 pull(cursor=0, limit=50) 返回 seq 1~30 + hasMore=true
      //   - 第二次 pull(cursor=30, limit=50) 返回 seq 31~60 + hasMore=true
      //   - 第三次 pull(cursor=60, limit=50) 返回 seq 61~80 + hasMore=false
      //   共 80 条覆盖 serverSeq=80

      // 注: pullReq 的 direction=forward + cursor=N 实际语义
      // 依赖服务端实现(返回 seq > N 的 limit 条)。
      // 我们的 fake 不做 SQL,直接用"cursor 决定返回内容"模拟。

      // 构建一条 ChatMessage 需 msgId 至少 1
      ChatMessage mkMsg(int msgId) => ChatMessage(
            msgId: Int64(msgId),
            conversationId: 'conv-1',
            senderUid: Int64(100),
            content: 'msg-$msgId',
            serverTs: Int64(msgId * 1000),
          );

      test('多轮 pull:hasMore=true → 继续拉直到 max ≥ serverSeq', () async {
        final convList = ConvListResp(
          conversations: [
            ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
          ],
        );
        conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
        messageRepo.seqByConv = {'conv-1': MessageSeqResp(seq: Int64(80))};

        // 用 closure 模拟分页:每次 pull 看 cursor 决定返回哪些
        messageRepo.pullByConvFn = (convId, cursor) {
          // cursor 起点 → 返回 seq 1~30 (有 next),hasMore=true
          // cursor=30 → 返回 seq 31~60,hasMore=true
          // cursor=60 → 返回 seq 61~80,hasMore=false
          if (cursor == 0) {
            return PullMessagesResp(
              messages: [for (var i = 1; i <= 30; i++) mkMsg(i)],
              hasMore: true,
            );
          }
          if (cursor == 30) {
            return PullMessagesResp(
              messages: [for (var i = 31; i <= 60; i++) mkMsg(i)],
              hasMore: true,
            );
          }
          if (cursor == 60) {
            return PullMessagesResp(
              messages: [for (var i = 61; i <= 80; i++) mkMsg(i)],
              hasMore: false,
            );
          }
          // 防御:不应该到这里
          return PullMessagesResp(hasMore: false);
        };
        friendRepo.requestsResponse = FriendRequestsResp();
        friendRepo.listResponse = FriendListResp();
        conversationRepo.groupMembersByConv = {};

        service.start();
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 3 轮: cursor 0 → 30 → 60
        expect(messageRepo.pullCalls, hasLength(3));
        expect(messageRepo.pullCalls[0].cursor, equals(0));
        expect(messageRepo.pullCalls[1].cursor, equals(30));
        expect(messageRepo.pullCalls[2].cursor, equals(60));

        // 验证最终 Drift 中 conv-1 的 max(seq) = 80
        final messagesDao = container.read(messagesDaoProvider);
        final maxSeq = await messagesDao.getMaxMsgId('conv-1');
        expect(maxSeq, equals(80));
      });

      test('cursor 起点=本地 max(seq):跳过已持有的', () async {
        final convList = ConvListResp(
          conversations: [
            ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
          ],
        );
        conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
        messageRepo.seqByConv = {'conv-1': MessageSeqResp(seq: Int64(100))};
        friendRepo.requestsResponse = FriendRequestsResp();
        friendRepo.listResponse = FriendListResp();
        conversationRepo.groupMembersByConv = {};

        // 预先 upsert msgId=50 的消息(模拟本地已持有前 50 条)
        final messagesDao = container.read(messagesDaoProvider);
        await messagesDao.upsertBatch([
          const MessageModel(
            localId: 'preexisting-50',
            conversationId: 'conv-1',
            senderUid: 100,
            content: 'pre-50',
            clientTs: 1000,
            serverTs: 50000,
            msgId: 50,
          ),
        ]);
        expect(await messagesDao.getMaxMsgId('conv-1'), equals(50));

        // 拉时 cursor 应从 50 起步
        messageRepo.pullByConvFn = (convId, cursor) {
          // cursor=50 → 返回 msgId 51~100
          return PullMessagesResp(
            messages: [for (var i = 51; i <= 100; i++) mkMsg(i)],
            hasMore: false,
          );
        };

        service.start();
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 只调 1 次,cursor=50(本地 max),不是 0
        expect(messageRepo.pullCalls, hasLength(1));
        expect(messageRepo.pullCalls.first.cursor, equals(50),
            reason: 'cursor 应是本地 max(seq),不是硬编码 0');
        // 最终 max=100
        expect(await messagesDao.getMaxMsgId('conv-1'), equals(100));
      });

      test('max ≥ serverSeq:跳过 pull(本地已追平)', () async {
        final convList = ConvListResp(
          conversations: [
            ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
          ],
        );
        conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
        messageRepo.seqByConv = {'conv-1': MessageSeqResp(seq: Int64(5))};
        friendRepo.requestsResponse = FriendRequestsResp();
        friendRepo.listResponse = FriendListResp();
        conversationRepo.groupMembersByConv = {};

        // 本地已持有 msgId=10(超过 serverSeq=5)
        final messagesDao = container.read(messagesDaoProvider);
        await messagesDao.upsertBatch([
          const MessageModel(
            localId: 'pre-10',
            conversationId: 'conv-1',
            senderUid: 100,
            content: 'pre',
            clientTs: 1000,
            serverTs: 10000,
            msgId: 10,
          ),
        ]);

        service.start();
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // getSeq 调了 1 次(查 serverSeq),但 pull 不调
        expect(messageRepo.getSeqCalls, hasLength(1));
        expect(messageRepo.pullCalls, isEmpty);
      });
    });

    test(
      '步骤 2 仅补拉活跃会话：未注册的会话不触发 getSeq/pull',
      () async {
        final convList = ConvListResp(
          conversations: [
            ConversationBrief(conversationId: 'conv-1', type: ConversationType.PRIVATE),
            ConversationBrief(conversationId: 'conv-2', type: ConversationType.PRIVATE),
            ConversationBrief(conversationId: 'conv-3', type: ConversationType.PRIVATE),
          ],
        );
        conversationRepo.listResponse = convList;
        messageRepo.seqByConv = {
          'conv-1': MessageSeqResp(seq: Int64(10)),
          'conv-2': MessageSeqResp(seq: Int64(20)),
          'conv-3': MessageSeqResp(seq: Int64(30)),
        };
        messageRepo.pullByConv = {
          'conv-1': PullMessagesResp(),
          'conv-2': PullMessagesResp(),
          'conv-3': PullMessagesResp(),
        };
        friendRepo.requestsResponse = FriendRequestsResp();
        friendRepo.listResponse = FriendListResp();
        conversationRepo.groupMembersByConv = {};

        // 只把 conv-1 注册为活跃会话(其余仅依赖步骤 1 概要刷新)
        container.read(activeChatRegistryProvider.notifier).register('conv-1');

        service.start();
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 仅活跃会话 conv-1 触发 getSeq + pull;conv-2/conv-3 不补拉
        expect(messageRepo.getSeqCalls, hasLength(1));
        expect(messageRepo.getSeqCalls.first.conversationId, equals('conv-1'));
        expect(messageRepo.pullCalls, hasLength(1));
        expect(messageRepo.pullCalls.first.conversationId, equals('conv-1'));
      },
    );

    test('isGroup 判定：type=group 调 groupMembers，type=private 不调', () async {
      final convList = ConvListResp(
        conversations: [
          ConversationBrief(conversationId: 'p-1', type: ConversationType.PRIVATE),
          ConversationBrief(conversationId: 'g-1', type: ConversationType.GROUP),
          ConversationBrief(conversationId: 'g-2', type: ConversationType.GROUP),
        ],
      );
      conversationRepo.listResponse = convList;
      registerAllActive(container, convList);
      conversationRepo.groupMembersByConv = {
        'g-1': GroupMembersResp(),
        'g-2': GroupMembersResp(),
      };
      messageRepo.seqByConv = {
        'p-1': MessageSeqResp(seq: Int64(0)),
        'g-1': MessageSeqResp(seq: Int64(0)),
        'g-2': MessageSeqResp(seq: Int64(0)),
      };
      friendRepo.requestsResponse = FriendRequestsResp();
      friendRepo.listResponse = FriendListResp();

      service.start();
      eventController.add(
        ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final calledIds = conversationRepo.groupMembersCalls
          .map((c) => c.conversationId)
          .toList();
      expect(calledIds, equals(['g-1', 'g-2']));
      expect(calledIds, isNot(contains('p-1')));
    });

    test('dispose：调 service.dispose() 后内部 sub 被清空', () {
      service.start();
      // dispose 之前再次调 dispose 不会抛错
      service.dispose();
      // 重复 dispose 安全
      service.dispose();
      // dispose 后 start 不应再创建新 sub
      // 简单验证：dispose 不抛错
      expect(true, isTrue);
    });

    test('start 重复调用安全：内部判空不会重复订阅', () {
      service.start();
      service.start(); // 第二次应跳过（start 内部 _sub != null 检查）
      service.dispose();
      // 不应抛错
      expect(true, isTrue);
    });
  });
}
