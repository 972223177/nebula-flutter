import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository_provider.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart' as proto;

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
  @override int? getCurrentUserId() => 100;
  @override String? getToken() => 'fake';
  @override bool hasToken() => true;
  @override bool isTokenExpired() => false;
  @override Future<void> saveToken(String t) async {}
  @override Future<void> clearToken() async {}
  @override Future<void> saveUserId(int uid) async {}
}

class _FakeGroupRepository extends GroupRepository {
  _FakeGroupRepository({this.members = const []}) : super(codec: _FakeCodec());
  bool createCalled = false;
  bool loadCalled = false;
  bool leaveCalled = false;
  bool kickCalled = false;
  bool inviteCalled = false;

  final List<proto.GroupMember> members;

  @override
  Future<CreateGroupResp> create(String name, List<int> memberUids, {ReadOnlyCancelToken? cancelToken}) async {
    createCalled = true;
    return CreateGroupResp(conversationId: 'g-test', name: name);
  }

  @override
  Future<GroupMembersResp> groupMembers(String groupId, {ReadOnlyCancelToken? cancelToken}) async {
    loadCalled = true;
    return GroupMembersResp(members: members);
  }

  @override Future<void> leave(String groupId, {ReadOnlyCancelToken? cancelToken}) async { leaveCalled = true; }
  @override Future<void> kick(String groupId, int uid, {ReadOnlyCancelToken? cancelToken}) async { kickCalled = true; }
  @override Future<ConvListResp> invite(String groupId, List<int> uids, {ReadOnlyCancelToken? cancelToken}) async {
    inviteCalled = true;
    return ConvListResp();
  }
  @override
  Future<void> update(String groupId, {String? name, String? avatarUrl, ReadOnlyCancelToken? cancelToken}) async {}
}

/// 可指定成员的 mock repo(用于 loadGroup + user_info enrich 集成测试)
class _FakeGroupRepositoryWithMembers extends _FakeGroupRepository {
  _FakeGroupRepositoryWithMembers(List<proto.GroupMember> members) : super(members: members);
}

void main() {
  group('GroupNotifier SSOT (Phase 7)', () {
    late AppDatabase db;
    late _FakeGroupRepository repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = _FakeGroupRepository();
    });

    tearDown(() async => await db.close());

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        groupRepositoryProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
    }

    test('build 初始 GroupInitial', () {
      final c = buildContainer();
      expect(c.read(groupNotifierProvider), isA<GroupInitial>());
      c.dispose();
    });

    test('createGroup 成功 → GroupLoaded', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final resp = await c.read(groupNotifierProvider.notifier).createGroup('测试', [101]);
      expect(repo.createCalled, isTrue);
      expect(resp!.conversationId, equals('g-test'));
      expect(c.read(groupNotifierProvider), isA<GroupLoaded>());
    });

    test('loadGroup 调 repo.groupMembers', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      expect(repo.loadCalled, isTrue);
    });

    test('inviteMember 调 repo.invite', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).inviteMember('g1', [200]);
      expect(repo.inviteCalled, isTrue);
    });

    test('kickMember 调 repo.kick + 立即删 group_members 行', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).createGroup('g', [100, 200]);
      // 预置一个成员到 db,模拟 loadGroup 后状态
      await db.groupMembersDao.upsert(
        const GroupMemberModel(
          uid: 200,
          groupId: 'g-test',
          username: 'bob',
          role: 'member',
          joinedAt: 0,
        ),
      );
      await c.read(groupNotifierProvider.notifier).kickMember('g-test', 200);
      expect(repo.kickCalled, isTrue);
      // Phase 7 SSOT:踢人后 db 行应已被删
      final remaining = await db.groupMembersDao.findByGroupAndUid('g-test', 200);
      expect(remaining, isNull);
    });

    test('leaveGroup 调 repo.leave + 清空成员 + 删除群会话行(P1-4)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      // 预置群会话行(conversationId == groupId)与本人成员行,模拟已加入状态
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'g1',
        userId: 100,
        type: 'group',
        name: '测试群',
        lastUpdatedAt: 0,
      ));
      await db.groupMembersDao.upsert(
        const GroupMemberModel(
          groupId: 'g1',
          uid: 100,
          username: 'me',
          role: 'member',
          joinedAt: 0,
        ),
      );
      await c.read(groupNotifierProvider.notifier).leaveGroup('g1');
      expect(repo.leaveCalled, isTrue);
      // 成员行应被清空
      expect(await db.groupMembersDao.findByGroupAndUid('g1', 100), isNull);
      // P1-4:退群后群会话行应被删,「我的群组」/主会话列表不再残留该群
      expect(await db.conversationsDao.findById('g1'), isNull);
    });

    test('onMembersUpdated → 写入 group_members db (Phase 7 SSOT)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(groupNotifierProvider.notifier).onMembersUpdated(
        'g1',
        GroupMembersResp(members: [
          proto.GroupMember(
            uid: Int64(1),
            username: 'alice',
            displayName: 'Alice',
            role: 'member',
            joinedAt: Int64(0),
          ),
        ]),
      );
      // 等待 fire-and-forget 写库
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final row = await db.groupMembersDao.findByGroupAndUid('g1', 1);
      expect(row, isNotNull);
      expect(row!.displayName, equals('Alice'));
    });

    test('loadGroup GroupLoaded 含 group + currentUserId(无 members 字段 — 由 DAO 订阅)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      final state = c.read(groupNotifierProvider);
      expect(state, isA<GroupLoaded>());
      final loaded = state as GroupLoaded;
      expect(loaded.group.groupId, equals('g1'));
      expect(loaded.currentUserId, equals(100));
    });

    test('updateGroup 成功 → GroupLoaded 保留原有数据', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      await c.read(groupNotifierProvider.notifier).updateGroup('g1', name: 'newname');
      final state = c.read(groupNotifierProvider);
      expect(state, isA<GroupLoaded>());
      final loaded = state as GroupLoaded;
      expect(loaded.group.name, equals('newname'));
    });

    test('loadGroup → group_members 写入 + user_info 跨表传播(覆盖式)', () async {
      // 预置 user_info 行(过期值)
      final userInfoDao = db.userInfoDao;
      await userInfoDao.upsert(const UserInfoModel(
        uid: 1,
        username: 'alice',
        displayName: 'Stale Local',
        avatarUrl: 'avatar-stale',
        updatedAt: 1000,
      ));
      // mock repo 返回 proto 成员
      repo = _FakeGroupRepositoryWithMembers([
        proto.GroupMember(
          uid: Int64(1),
          username: 'alice',
          displayName: 'Alice Fresh',
          avatarUrl: 'avatar-fresh',
          role: 'member',
          joinedAt: Int64(0),
        ),
      ]);
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');

      // Phase 7 SSOT:从 db 读(group_members 表是 SSOT)
      final member = await db.groupMembersDao.findByGroupAndUid('g1', 1);
      expect(member, isNotNull);
      expect(member!.displayName, equals('Alice Fresh'));
      expect(member.avatarUrl, equals('avatar-fresh'));
      expect(member.groupId, equals('g1'));

      // user_info 也被覆盖
      final userInfo = await userInfoDao.findByUid(1);
      expect(userInfo!.displayName, equals('Alice Fresh'));
      expect(userInfo.avatarUrl, equals('avatar-fresh'));
    });

    test('loadGroup → user_info 不存在时,成员从 proto 写入 + db 持久化', () async {
      repo = _FakeGroupRepositoryWithMembers([
        proto.GroupMember(
          uid: Int64(99),
          username: 'bob',
          displayName: 'Bob Proto',
          avatarUrl: 'avatar-bob',
          role: 'member',
          joinedAt: Int64(0),
        ),
      ]);
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');

      final member = await db.groupMembersDao.findByGroupAndUid('g1', 99);
      expect(member, isNotNull);
      expect(member!.displayName, equals('Bob Proto'));
      // user_info 也被写入
      final userInfo = await db.userInfoDao.findByUid(99);
      expect(userInfo, isNotNull);
      expect(userInfo!.displayName, equals('Bob Proto'));
    });

    test('loadGroup → watchByGroup stream 推送新成员', () async {
      repo = _FakeGroupRepositoryWithMembers([
        proto.GroupMember(
          uid: Int64(1),
          username: 'alice',
          displayName: 'Alice',
          role: 'member',
          joinedAt: Int64(0),
        ),
      ]);
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');

      // 订阅 group_members stream,等第一帧
      final first = await db.groupMembersDao
          .watchByGroup('g1')
          .firstWhere((rows) => rows.isNotEmpty);
      expect(first, hasLength(1));
      expect(first.first.displayName, equals('Alice'));
    });
  });
}
