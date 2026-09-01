import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/providers/group_info_view_model.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';
import '../../../core/services/grpc/fakes/fake_grpc_caller.dart';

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
  int? getCurrentUserId() => 1;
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

/// 底层 groupNotifier 的替身：loadGroup 立即进入 GroupLoaded，
/// updateGroup 直接抛出权限错误(模拟服务端 1404)。
class _FakeGroupNotifier extends GroupNotifier {
  /// 记录入口 loadGroup 是否被透传了 cancelToken(方案 A 修复后应为 false)。
  bool loadGroupCalledWithToken = false;

  @override
  Future<void> loadGroup(String groupId, {CancelToken? cancelToken}) async {
    loadGroupCalledWithToken = cancelToken != null;
    state = GroupLoaded(
      group: GroupModel(
        groupId: groupId,
        name: '群',
        ownerUid: 1,
        createdAt: 0,
      ),
      currentUserId: 1,
    );
  }

  @override
  Future<void> updateGroup(String groupId,
      {String? name, String? avatarUrl, CancelToken? cancelToken}) async {
    throw const ServerException('仅群主可编辑群信息', code: 1404);
  }
}

/// 模拟网络未返回的全局 notifier：loadGroup 不改变 state（保持 GroupInitial），
/// 用于验证「本地缓存兜底秒开」路径。
class _PendingGroupNotifier extends GroupNotifier {
  @override
  Future<void> loadGroup(String groupId, {CancelToken? cancelToken}) async {}
}

void main() {
  group('GroupInfoPageNotifier 错误处理', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async => await db.close());

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        groupNotifierProvider.overrideWith(() => _FakeGroupNotifier()),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
    }

    test('updateGroup 失败 应 清除 operating 态并保留 errorMessage(不卡 loading)',
        () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final vm = c.read(groupInfoViewModelProvider.notifier);
      final fake = c.read(groupNotifierProvider.notifier) as _FakeGroupNotifier;

      await vm.loadGroup('g1');
      await Future<void>.value();
      // 进入可交互的 Ready 态
      expect(c.read(groupInfoViewModelProvider), isA<GroupInfoPageReady>());

      // 方案 A 回归:入口 load 不应把页面级 cancelToken 透传给全局 notifier,
      // 否则全局 notifier 置 GroupLoading 触发 VM rebuild 会误取消在途请求。
      expect(fake.loadGroupCalledWithToken, isFalse);

      // 调用底层会抛 1404 的 updateGroup
      await vm.updateGroup('g1', name: 'new');
      final st = c.read(groupInfoViewModelProvider) as GroupInfoPageReady;

      // 关键回归:失败不再卡在 operating 态(loading 清除),且错误被记录展示
      expect(st.operatingMessage, isNull);
      expect(st.errorMessage, isNotNull);
      expect(st.errorMessage, contains('仅群主可编辑群信息'));
    });

    test('本地缓存存在 网络未返回 应 立即 Ready 秒开(本地群名,ownerUid 未解析 → isOwner false)',
        () async {
      // 预置 conversations 群行（群列表页刚展示过同一行 → 本地必有）
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'g1',
        userId: 1,
        type: ConversationType.GROUP,
        name: '本地群名',
        lastUpdatedAt: 0,
      ));
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        groupNotifierProvider.overrideWith(() => _PendingGroupNotifier()),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        grpcCodecProvider.overrideWithValue(_FakeCodec()),
      ]);
      addTearDown(c.dispose);
      final vm = c.read(groupInfoViewModelProvider.notifier);

      await vm.loadGroup('g1');
      final st = c.read(groupInfoViewModelProvider);

      // 网络未返回（GroupInitial）时也立即 Ready：本地缓存兜底秒开
      expect(st, isA<GroupInfoPageReady>());
      final ready = st as GroupInfoPageReady;
      expect(ready.group.name, '本地群名');
      // 本地无成员缓存 → ownerUid=-1 → isOwner 恒 false，不误显示仅群主可见入口
      expect(ready.isOwner, isFalse);
    });

    test('网络数据就绪 应 覆盖本地缓存兜底(权威 GroupLoaded 接管)', () async {
      await db.conversationsDao.upsert(const ConversationModel(
        conversationId: 'g1',
        userId: 1,
        type: ConversationType.GROUP,
        name: '本地群名',
        lastUpdatedAt: 0,
      ));
      final c = buildContainer(); // _FakeGroupNotifier: loadGroup → GroupLoaded
      final vm = c.read(groupInfoViewModelProvider.notifier);

      await vm.loadGroup('g1');
      final st = c.read(groupInfoViewModelProvider) as GroupInfoPageReady;

      // 网络权威数据覆盖本地兜底
      expect(st.group.name, '群'); // fake GroupLoaded 的 name
      expect(st.group.ownerUid, 1);
      expect(st.isOwner, isTrue);
    });
  });
}
