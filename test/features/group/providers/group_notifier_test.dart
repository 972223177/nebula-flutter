import 'package:drift/native.dart';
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
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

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
  _FakeGroupRepository() : super(codec: _FakeCodec());
  bool createCalled = false;
  bool loadCalled = false;
  bool leaveCalled = false;
  bool kickCalled = false;
  bool inviteCalled = false;

  @override
  Future<CreateGroupResp> create(String name, List<int> memberUids, {CancelToken? cancelToken}) async {
    createCalled = true;
    return CreateGroupResp(conversationId: 'g-test', name: name);
  }

  @override
  Future<GroupMembersResp> groupMembers(String groupId, {CancelToken? cancelToken}) async {
    loadCalled = true;
    return GroupMembersResp(members: []);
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
  });
}
