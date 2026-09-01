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
import '../../../core/services/grpc/fakes/fake_grpc_caller.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/core/models/group_member_model.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository_provider.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';
import 'package:nebula_flutter/core/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart' as proto;
import 'package:nebula_flutter/generated/nebula/group/group.pbenum.dart';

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
  _FakeGroupRepositoryWithMembers(List<proto.GroupMember> members) : super(members: members);
}

/// update 必失败的 repo(用于验证局部写操作失败不污染全局 GroupLoaded)
class _FailingUpdateRepo extends _FakeGroupRepository {
  _FailingUpdateRepo() : super();
  @override
  Future<void> update(String groupId, {String? name, String? avatarUrl, CancelToken? cancelToken}) async {
    throw const ServerException('仅群主可编辑群信息', code: 1404);
  }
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

    test('loadGroup ownerUid 应从成员列表 role==owner 推导(非当前用户)', () async {
      // 当前用户是 100，真实群主是 999。旧实现把 ownerUid 错写成当前用户，
      // 导致所有成员都被误判为群主、看到仅群主可见的入口。
      final members = [
        proto.GroupMember(uid: Int64(100), username: 'u100', role: GroupMemberRole.MEMBER),
        proto.GroupMember(uid: Int64(999), username: 'u999', role: GroupMemberRole.OWNER),
      ];
      final repoWithMembers = _FakeGroupRepository(members: members);
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        groupRepositoryProvider.overrideWithValue(repoWithMembers),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
      addTearDown(c.dispose);
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      final st = c.read(groupNotifierProvider);
      expect(st, isA<GroupLoaded>());
      final loaded = st as GroupLoaded;
      // 真实群主(999)优先，而非当前用户(100)
      expect(loaded.group.ownerUid, equals(999));
      expect(loaded.group.ownerUid, isNot(equals(100)));
      expect(loaded.currentUserId, equals(100));
    });

    test('updateGroup 失败 应保持 GroupLoaded 并 rethrow(不污染全局错误态)', () async {
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        groupRepositoryProvider.overrideWithValue(_FailingUpdateRepo()),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
      addTearDown(c.dispose);
      // 先加载成 GroupLoaded
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      expect(c.read(groupNotifierProvider), isA<GroupLoaded>());
      // 调用失败应上抛异常(由原调用方 groupInfoViewModel 捕获展示)
      expect(
        () => c.read(groupNotifierProvider.notifier).updateGroup('g1', name: 'x'),
        throwsA(isA<AppException>()),
      );
      // 全局 state 仍未转 GroupError，群信息页得以重建 Ready 并清除 operating 态
      expect(c.read(groupNotifierProvider), isA<GroupLoaded>());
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
          role: GroupMemberRole.MEMBER,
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
        type: ConversationType.GROUP,
        name: '测试群',
        lastUpdatedAt: 0,
      ));
      await db.groupMembersDao.upsert(
        const GroupMemberModel(
          groupId: 'g1',
          uid: 100,
          username: 'me',
          role: GroupMemberRole.MEMBER,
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
            role: GroupMemberRole.MEMBER,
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

    test('loadGroup 同群已加载 应 静默刷新(不经过 GroupLoading,避免进页面闪骨架/打断过渡)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final states = <GroupState>[];
      final sub = c.listen<GroupState>(groupNotifierProvider, (_, next) {
        states.add(next);
      }, fireImmediately: true);
      // 首次加载：Loading → Loaded
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      states.clear();
      // 同群再次加载（重复进入群信息页 / 下拉刷新）：应静默，不闪 Loading
      await c.read(groupNotifierProvider.notifier).loadGroup('g1');
      expect(states.whereType<GroupLoading>(), isEmpty);
      expect(c.read(groupNotifierProvider), isA<GroupLoaded>());
      sub.close();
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
          role: GroupMemberRole.MEMBER,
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
          role: GroupMemberRole.MEMBER,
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
          role: GroupMemberRole.MEMBER,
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
