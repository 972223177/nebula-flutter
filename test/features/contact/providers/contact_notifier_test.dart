import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';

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

class _FakeFriendRepository extends FriendRepository {
  _FakeFriendRepository() : super(codec: _FakeCodec());
  bool acceptCalled = false;
  bool rejectCalled = false;
  bool deleteCalled = false;
  bool addCalled = false;
  List<FriendRequestItem> mockRequests = [];
  List<FriendBrief> mockFriends = [];

  @override
  Future<FriendRequestsResp> requests({
    FriendRequestDirection direction = FriendRequestDirection.INCOMING,
    CancelToken? cancelToken,
  }) async {
    return FriendRequestsResp(requests: mockRequests);
  }

  @override
  Future<FriendListResp> list({int cursor = 0, int limit = 50, CancelToken? cancelToken}) async {
    return FriendListResp(friends: mockFriends);
  }

  @override
  Future<void> accept(int requestId, {CancelToken? cancelToken}) async {
    acceptCalled = true;
  }

  @override
  Future<void> reject(int requestId, {CancelToken? cancelToken}) async {
    rejectCalled = true;
  }

  @override
  Future<void> delete(int uid, {CancelToken? cancelToken}) async {
    deleteCalled = true;
  }

  @override
  Future<FriendAddResp> add(int toUid, {String? message, CancelToken? cancelToken}) async {
    addCalled = true;
    return FriendAddResp();
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────

Future<ContactLoaded> _waitForLoaded(
  ProviderContainer container, {
  int maxIterations = 30,
}) async {
  for (int i = 0; i < maxIterations; i++) {
    final s = container.read(contactNotifierProvider);
    if (s is ContactLoaded) return s;
    if (s is ContactError) fail('不应出现 ContactError: ${s.message}');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('ContactNotifier 在 ${maxIterations * 25}ms 内未到 ContactLoaded');
}

// ── Tests ─────────────────────────────────────────────────────────────────

void main() {
  group('ContactNotifier SSOT', () {
    late AppDatabase db;
    late _FakeFriendRepository repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = _FakeFriendRepository();
    });

    tearDown(() async {
      await db.close();
    });

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        friendRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        // P0:用 fake engine 的无 isolate broadcast stream 替代真实 push 流
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
    }

    test('build 初始状态 应返回 ContactLoading', () {
      final c = buildContainer();
      addTearDown(c.dispose);
      final s = c.read(contactNotifierProvider);
      expect(s, isA<ContactLoading>());
    });

    test('dao.upsert friends + reqs 后 stream 推 state 应反映', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      // repo 默认返回空
      await _waitForLoaded(c);

      // 直接写库
      await db.friendsDao.upsert(
        const FriendModel(uid: 1, displayName: 'Alice'),
        userId: '100',
      );
      await db.friendsDao.upsert(
        const FriendModel(uid: 2, displayName: 'Bob'),
        userId: '100',
      );
      await db.friendRequestsDao.upsert(const FriendRequestModel(
        requestId: 1,
        fromUid: 200,
        toUid: 100,
        fromUsername: '请求者',
        status: FriendRequestStatus.PENDING,
      ));

      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(contactNotifierProvider) as ContactLoaded;
        if (s.friends.length == 2 && s.incomingRequests.length == 1) {
          expect(s.hasUnreadRequests, isTrue);
          // 拼音分组
          expect(s.groupedFriends['A'], isNotNull);
          expect(s.groupedFriends['A']!.first.display, equals('Alice'));
          return;
        }
      }
      fail('dao.upsert 后 stream 推 state 未在 750ms 内反映');
    });

    test('空好友列表 应返回空 group 且 reqs 正常', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);
      // repo 默认返回空 friends + 空 reqs
      final s = c.read(contactNotifierProvider) as ContactLoaded;
      expect(s.friends, isEmpty);
      expect(s.groupedFriends, isEmpty);
      expect(s.hasUnreadRequests, isFalse);
    });

    test('拼音分组 应按显示名首字母分组', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      await db.friendsDao.upsert(
        const FriendModel(uid: 1, displayName: 'Alice'),
        userId: '100',
      );
      await db.friendsDao.upsert(
        const FriendModel(uid: 2, displayName: 'Bob'),
        userId: '100',
      );
      await db.friendsDao.upsert(
        const FriendModel(uid: 3, displayName: 'Charlie'),
        userId: '100',
      );

      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(contactNotifierProvider) as ContactLoaded;
        if (s.friends.length == 3) {
          expect(s.groupedFriends.keys, containsAll(<String>['A', 'B', 'C']));
          return;
        }
      }
      fail('拼音分组在 750ms 内未完成');
    });

    test('acceptRequest 应调用 repo.accept 并改写 req.status 为 ACCEPTED', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      // 直接写一个 PENDING req
      await db.friendRequestsDao.upsert(const FriendRequestModel(
        requestId: 1,
        fromUid: 200,
        toUid: 100,
        fromUsername: '申请人',
        status: FriendRequestStatus.PENDING,
      ));
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(contactNotifierProvider) as ContactLoaded;
        if (s.incomingRequests.length == 1) break;
      }

      await c.read(contactNotifierProvider.notifier).acceptRequest(1);
      expect(repo.acceptCalled, isTrue);

      // P1:通过 DAO 直接验证 status 已更新(用 watchAll 而非 watchPending,
      // 因为 ACCEPTED 不出现在 PENDING 过滤中)
      final reqs = await db.friendRequestsDao.watchAll(100).first;
      expect(reqs.where((r) => r.requestId == 1 && r.status == FriendRequestStatus.ACCEPTED).length,
          equals(1));
    });

    test('rejectRequest 应调用 repo.reject', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      await c.read(contactNotifierProvider.notifier).rejectRequest(1);
      expect(repo.rejectCalled, isTrue);
    });

    test('deleteFriend 应调用 repo.delete', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      await c.read(contactNotifierProvider.notifier).deleteFriend(101);
      expect(repo.deleteCalled, isTrue);
    });

    test('addFriend 应调用 repo.add', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      await c.read(contactNotifierProvider.notifier).addFriend(999);
      expect(repo.addCalled, isTrue);
    });

    test('好友请求流变化 不应重算拼音分组（groupedFriends 实例稳定）', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      // 写好友，等待分组稳定
      await db.friendsDao.upsert(
        const FriendModel(uid: 1, displayName: 'Alice'),
        userId: '100',
      );
      await db.friendsDao.upsert(
        const FriendModel(uid: 2, displayName: 'Bob'),
        userId: '100',
      );
      Map<String, List<FriendModel>> before = const {};
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(contactNotifierProvider) as ContactLoaded;
        if (s.friends.length == 2) {
          before = s.groupedFriends;
          break;
        }
      }
      expect(before, isNotEmpty);

      // 仅变更好友请求流（好友源不变），触发 emitState 但不应重算拼音分组。
      await db.friendRequestsDao.upsert(const FriendRequestModel(
        requestId: 1,
        fromUid: 200,
        toUid: 100,
        fromUsername: '申请人',
        status: FriendRequestStatus.PENDING,
      ));
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(contactNotifierProvider) as ContactLoaded;
        if (s.incomingRequests.length == 1) {
          // 同一 Map 实例复用，避免每次推送都重算 groupFriendsByPinyin（U5/B2）。
          expect(identical(s.groupedFriends, before), isTrue);
          return;
        }
      }
      fail('好友请求流变化后未在 750ms 内反映且复用分组');
    });

    test('markRequestsRead 应清除红点', () async {      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(contactNotifierProvider);
      await _waitForLoaded(c);

      // 写 PENDING req
      await db.friendRequestsDao.upsert(const FriendRequestModel(
        requestId: 1,
        fromUid: 200,
        toUid: 100,
        fromUsername: '申请人',
        status: FriendRequestStatus.PENDING,
      ));
      for (int i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final s = c.read(contactNotifierProvider) as ContactLoaded;
        if (s.incomingRequests.length == 1) break;
      }

      c.read(contactNotifierProvider.notifier).markRequestsRead();
      final s = c.read(contactNotifierProvider) as ContactLoaded;
      expect(s.hasUnreadRequests, isFalse);
    });
  });
}
