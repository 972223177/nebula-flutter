import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

// ==========================================================================
// Fakes
// ==========================================================================

class FakeGrpcEngine extends GrpcEngine {
  FakeGrpcEngine();
}

class FakeGrpcCodec extends GrpcCodec {
  FakeGrpcCodec() : super(FakeGrpcEngine());
}

class FakeFriendRepository extends FriendRepository {
  FakeFriendRepository() : super(codec: FakeGrpcCodec());

  bool acceptCalled = false;
  bool rejectCalled = false;
  bool deleteCalled = false;
  bool addCalled = false;

  @override
  Future<FriendRequestsResp> requests() async {
    return FriendRequestsResp(
      requests: [
        FriendRequestItem(
          requestId: Int64(1),
          fromUid: Int64(200),
          fromUsername: '请求用户',
          fromAvatar: '',
          message: '加个好友',
          status: 'PENDING',
          createdAt: Int64(1000),
        ),
      ],
    );
  }

  @override
  Future<FriendListResp> list({int cursor = 0, int limit = 50}) async {
    return FriendListResp(
      friends: [
        FriendBrief(
          uid: Int64(101),
          username: 'alice',
          displayName: 'Alice',
          avatarUrl: '',
          status: 1,
          createdAt: Int64(1000),
        ),
        FriendBrief(
          uid: Int64(102),
          username: 'bob',
          displayName: 'Bob',
          avatarUrl: '',
          status: 1,
          createdAt: Int64(2000),
        ),
        FriendBrief(
          uid: Int64(103),
          username: 'charlie',
          displayName: 'Charlie',
          avatarUrl: '',
          status: 1,
          createdAt: Int64(3000),
        ),
      ],
    );
  }

  @override
  Future<void> accept(int requestId) async {
    acceptCalled = true;
  }

  @override
  Future<void> reject(int requestId) async {
    rejectCalled = true;
  }

  @override
  Future<void> delete(int uid) async {
    deleteCalled = true;
  }

  @override
  Future<FriendAddResp> add(int toUid, {String? message}) async {
    addCalled = true;
    return FriendAddResp();
  }
}

class FakePushEventDispatcherForContact extends PushEventDispatcher {
  FakePushEventDispatcherForContact() : super(FakeGrpcCodec());

  final onChatMessageController = StreamController<ChatMessage>.broadcast();
  final onReadReceiptController =
      StreamController<ReadReceiptPayload>.broadcast();
  final onDeliveryAckController =
      StreamController<DeliveryAckPayload>.broadcast();
  final onFriendRequestController =
      StreamController<FriendRequestPayload>.broadcast();
  final onFriendAcceptedController =
      StreamController<FriendAcceptedPayload>.broadcast();

  @override
  Stream<ChatMessage> get onChatMessage => onChatMessageController.stream;

  @override
  Stream<ReadReceiptPayload> get onReadReceipt =>
      onReadReceiptController.stream;

  @override
  Stream<DeliveryAckPayload> get onDeliveryAck =>
      onDeliveryAckController.stream;

  @override
  Stream<FriendRequestPayload> get onFriendRequest =>
      onFriendRequestController.stream;

  @override
  Stream<FriendAcceptedPayload> get onFriendAccepted =>
      onFriendAcceptedController.stream;

  void dispose() {
    onChatMessageController.close();
    onReadReceiptController.close();
    onDeliveryAckController.close();
    onFriendRequestController.close();
    onFriendAcceptedController.close();
  }
}

// ==========================================================================
// Tests
// ==========================================================================

void main() {
  group('ContactNotifier', () {
    test('build 初始状态 应返回 ContactLoading', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      final state = container.read(contactNotifierProvider);
      expect(state, isA<ContactLoading>());

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('_loadAll 完成后 应返回 ContactLoaded', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      // 等 _loadAll 完成
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final s = container.read(contactNotifierProvider);
        if (s is ContactLoaded) {
          expect(s.friends.length, equals(3));
          expect(s.incomingRequests.length, equals(1));
          expect(s.hasUnreadRequests, isTrue);
          break;
        }
        if (s is ContactError) {
          fail('不应出现 ContactError: ${s.message}');
        }
        if (i == 19) {
          fail('_loadAll 在 ${(i + 1) * 50}ms 内未能完成加载');
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('好友列表 应按拼音分组', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final s = container.read(contactNotifierProvider);
        if (s is ContactLoaded) {
          // Alice → A, Bob → B, Charlie → C
          expect(s.groupedFriends.containsKey('A'), isTrue);
          expect(s.groupedFriends.containsKey('B'), isTrue);
          expect(s.groupedFriends.containsKey('C'), isTrue);
          expect(s.groupedFriends['A']!.first.display, equals('Alice'));
          break;
        }
        if (s is ContactError) {
          fail('不应出现 ContactError: ${s.message}');
        }
        if (i == 19) {
          fail('拼音分组在 ${(i + 1) * 50}ms 内未能完成');
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('acceptRequest 应调用 repo.accept', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      await container.read(contactNotifierProvider.notifier).acceptRequest(1);

      expect(fakeRepo.acceptCalled, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('rejectRequest 应调用 repo.reject', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      await container.read(contactNotifierProvider.notifier).rejectRequest(1);

      expect(fakeRepo.rejectCalled, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('deleteFriend 应调用 repo.delete', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      await container.read(contactNotifierProvider.notifier).deleteFriend(101);

      expect(fakeRepo.deleteCalled, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('addFriend 应调用 repo.add', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      await container.read(contactNotifierProvider.notifier).addFriend(999);

      expect(fakeRepo.addCalled, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('markRequestsRead 应清除红点', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      // 等 _loadAll 完成（有 1 个请求，hasUnreadRequests=true）
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final s = container.read(contactNotifierProvider);
        if (s is ContactLoaded) {
          expect(s.hasUnreadRequests, isTrue);
          break;
        }
        if (i == 19) {
          fail('初始加载在 ${(i + 1) * 50}ms 内未能完成');
        }
      }

      // 调用 markRequestsRead
      container.read(contactNotifierProvider.notifier).markRequestsRead();

      final s = container.read(contactNotifierProvider) as ContactLoaded;
      expect(s.hasUnreadRequests, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('收到 FRIEND_REQUEST push 应追加申请并显示红点', () async {
      final fakeRepo = FakeFriendRepository();
      final fakeDispatcher = FakePushEventDispatcherForContact();

      final container = ProviderContainer(overrides: [
        friendRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
      ]);

      // 等初始加载完成
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final s = container.read(contactNotifierProvider);
        if (s is ContactLoaded) break;
        if (i == 19) fail('初始加载未能完成');
      }

      // 模拟收到好友请求 push
      final payload = FriendRequestPayload(
        requestId: Int64(2),
        fromUid: Int64(300),
        fromUsername: '新朋友',
        fromAvatar: '',
        message: '你好',
      );
      fakeDispatcher.onFriendRequestController.add(payload);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final s = container.read(contactNotifierProvider) as ContactLoaded;
      expect(s.incomingRequests.length, equals(2)); // 原有的1个 + 新的1个
      expect(s.hasUnreadRequests, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });
  });
}
