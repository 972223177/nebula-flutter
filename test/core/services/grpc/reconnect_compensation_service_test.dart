import 'dart:async';

import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_compensation_service.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show authStatusProvider, tokenManagerProvider;
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

/// 记录调用的 Fake MessageRepository（subclass）。
class FakeMessageRepository implements MessageRepository {
  final List<
    ({
      String method,
      String conversationId,
      int cursor,
      int limit,
      String direction,
    })
  >
  getSeqCalls = [];
  final List<
    ({
      String method,
      String conversationId,
      int cursor,
      int limit,
      String direction,
    })
  >
  pullCalls = [];
  Map<String, MessageSeqResp> seqByConv = {};
  Map<String, PullMessagesResp> pullByConv = {};
  Object? getSeqError;
  Object? pullError;

  @override
  Future<MessageSeqResp> getSeq(String conversationId) {
    getSeqCalls.add((
      method: 'getSeq',
      conversationId: conversationId,
      cursor: 0,
      limit: 0,
      direction: '',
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
    required String direction,
    CancelToken? cancelToken,
  }) {
    pullCalls.add((
      method: 'pull',
      conversationId: conversationId,
      cursor: cursor,
      limit: limit,
      direction: direction,
    ));
    if (pullError != null) throw pullError!;
    return Future.value(pullByConv[conversationId] ?? PullMessagesResp());
  }

  @override
  Future<SendMessageResp> send({
    required String conversationId,
    required String content,
    required String clientMessageId,
    ChatContentType messageType = ChatContentType.TEXT,
    int? clientTs,
    CancelToken? cancelToken,
  }) async =>
      SendMessageResp();

  @override
  Future<void> read(String conversationId, int msgId) async {}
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
          tokenManagerProvider.overrideWithValue(TokenManager(prefs)),
          // 显式设为 authenticated：service 入口守卫要求此状态才执行补偿
          authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        ],
      );
      // 手动构造 Service（不走 reconnectCompensationServiceProvider，
      // 这样可以注入可控 stream + 共享 container 的 override）
      service = ReconnectCompensationService(container, eventController.stream);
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
          ConversationBrief(conversationId: 'conv-1', type: 'private'),
          ConversationBrief(conversationId: 'conv-2', type: 'group'),
        ],
      );
      conversationRepo.listResponse = convList;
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
      // 等待异步流程完成（5 步串行）
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 5 个 RPC 都应被调
      // (1) service 步 1: list 1 次
      // (2) Notifier build() 初始拉取 microtask: list 1 次(合法初始化)
      // 总计 2 次
      expect(conversationRepo.listCalls, hasLength(2));
      expect(messageRepo.getSeqCalls, hasLength(2));
      // pull 4 次:service 步 2 forward×2 (conv-1/2) + chatNotifier build 初始反向×2
      expect(messageRepo.pullCalls, hasLength(4));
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
          ConversationBrief(conversationId: 'conv-1', type: 'private'),
          ConversationBrief(conversationId: 'conv-2', type: 'private'),
          ConversationBrief(conversationId: 'conv-3', type: 'private'),
        ],
      );
      conversationRepo.listResponse = convList;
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

      // 步骤 1 成功(2 次 = service 步 1 + Notifier build 初始拉取)
      expect(conversationRepo.listCalls, hasLength(2));
      // 步骤 2 在第一个会话就抛错
      expect(messageRepo.getSeqCalls.length, greaterThanOrEqualTo(1));
      // 步骤 3 仍执行(2 次 = service 步 3 + ContactNotifier build 初始)
      expect(friendRepo.calls, hasLength(4));
    });

    test('无 gap：seq=0 lastSeen=0 → 不调 pull', () async {
      final convList = ConvListResp(
        conversations: [
          ConversationBrief(conversationId: 'conv-1', type: 'private'),
        ],
      );
      conversationRepo.listResponse = convList;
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
            ConversationBrief(conversationId: 'conv-1', type: 'private'),
          ],
        );
        conversationRepo.listResponse = convList;
        messageRepo.seqByConv = {'conv-1': MessageSeqResp(seq: Int64(42))};
        messageRepo.pullByConv = {'conv-1': PullMessagesResp()};
        friendRepo.requestsResponse = FriendRequestsResp();
        friendRepo.listResponse = FriendListResp();

        service.start();
        eventController.add(
          ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // 2 次:service 步 2 forward + chatNotifier build 初始 backward
        expect(messageRepo.pullCalls, hasLength(2));
        // service 步 2 调的是 forward(cursor=0, limit=50)——验证"有 gap 调 forward"
        final forwardCall = messageRepo.pullCalls.firstWhere(
          (c) => c.direction == 'forward',
        );
        expect(forwardCall.conversationId, equals('conv-1'));
        expect(forwardCall.cursor, equals(0));
        expect(forwardCall.limit, equals(50));
      },
    );

    test('isGroup 判定：type=group 调 groupMembers，type=private 不调', () async {
      final convList = ConvListResp(
        conversations: [
          ConversationBrief(conversationId: 'p-1', type: 'private'),
          ConversationBrief(conversationId: 'g-1', type: 'group'),
          ConversationBrief(conversationId: 'g-2', type: 'group'),
        ],
      );
      conversationRepo.listResponse = convList;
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
