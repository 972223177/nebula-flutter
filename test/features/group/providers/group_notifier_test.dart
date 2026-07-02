import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository_provider.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super();
}

class _FakeCodec extends GrpcCodec {
  _FakeCodec() : super(_FakeEngine());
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

  final List<GroupMember> members;

  @override
  Future<CreateGroupResp> create(String name, List<int> memberUids, {CancelToken? cancelToken}) async {
    createCalled = true;
    return CreateGroupResp(conversationId: 'g-test', name: name);
  }

  @override
  Future<GroupMembersResp> groupMembers(String groupId, {CancelToken? cancelToken}) async {
    loadCalled = true;
    return GroupMembersResp(members: members);
  }

  @override Future<void> leave(String groupId, {CancelToken? cancelToken}) async { leaveCalled = true; }
  @override Future<void> kick(String groupId, int uid, {CancelToken? cancelToken}) async { kickCalled = true; }
  @override Future<ConvListResp> invite(String groupId, List<int> uids, {CancelToken? cancelToken}) async {
    inviteCalled = true;
    return ConvListResp();
  }
  @override
  Future<void> update(String groupId, {String? name, String? avatarUrl, CancelToken? cancelToken}) async {}
}

/// 可指定成员的 mock repo(用于 loadGroup + user_info enrich 集成测试)
class _FakeGroupRepositoryWithMembers extends _FakeGroupRepository {
  _FakeGroupRepositoryWithMembers(List<GroupMember> members) : super(members: members);
}

void main() {
  group('GroupNotifier SSOT', () {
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

    test('kickMember 调 repo.kick', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).createGroup('g', [100, 200]);
      await c.read(groupNotifierProvider.notifier).kickMember('g-test', 200);
      expect(repo.kickCalled, isTrue);
    });

    test('leaveGroup 调 repo.leave', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).leaveGroup('g1');
      expect(repo.leaveCalled, isTrue);
    });

    test('onMembersUpdated → GroupLoaded', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      c.read(groupNotifierProvider.notifier).onMembersUpdated('g1', GroupMembersResp(members: []));
      expect(c.read(groupNotifierProvider), isA<GroupLoaded>());
    });

    test('loadGroup GroupLoaded 含 group+members+currentUserId', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      final state = c.read(groupNotifierProvider);
      expect(state, isA<GroupLoaded>());
      final loaded = state as GroupLoaded;
      expect(loaded.members, isNotNull);
      expect(loaded.currentUserId, isNotNull);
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

    test('loadGroup 后服务端数据 → 覆盖式写入 user_info(信任后端)', () async {
      // 预置 user_info 行(过期值,模拟本地缓存)
      final userInfoDao = db.userInfoDao;
      await userInfoDao.upsert(UserInfoModel(
        uid: 1,
        username: 'alice',
        displayName: 'Stale Local',
        avatarUrl: 'avatar-stale',
        updatedAt: 1000,
      ));
      // mock repo 返回 proto 成员(后端最新)
      repo = _FakeGroupRepositoryWithMembers([
        GroupMember(
          uid: Int64(1),
          username: 'alice',
          displayName: 'Alice Fresh', // 后端最新
          avatarUrl: 'avatar-fresh',
          role: 'member',
          joinedAt: Int64(0),
        ),
      ]);
      final c = buildContainer();
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      final state = c.read(groupNotifierProvider) as GroupLoaded;
      expect(state.members, hasLength(1));
      // 应显示后端最新值(user_info 已被覆盖)
      expect(state.members[0].displayName, equals('Alice Fresh'));
      expect(state.members[0].avatarUrl, equals('avatar-fresh'));
      // 验证 user_info 已被覆盖
      final userInfo = await userInfoDao.findByUid(1);
      expect(userInfo!.displayName, equals('Alice Fresh'));
      expect(userInfo.avatarUrl, equals('avatar-fresh'));
    });

    test('loadGroup 后 user_info 不存在 → 成员用 proto 字段并写入 user_info', () async {
      // mock repo 返回 proto 成员,user_info 表为空
      repo = _FakeGroupRepositoryWithMembers([
        GroupMember(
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
      final state = c.read(groupNotifierProvider) as GroupLoaded;
      expect(state.members, hasLength(1));
      // user_info 不存在,写入并用 proto
      expect(state.members[0].displayName, equals('Bob Proto'));
      expect(state.members[0].avatarUrl, equals('avatar-bob'));
      // loadGroup 应已把 bob upsert 到 user_info
      final userInfo = await db.userInfoDao.findByUid(99);
      expect(userInfo, isNotNull);
      expect(userInfo!.displayName, equals('Bob Proto'));
    });
  });
}
