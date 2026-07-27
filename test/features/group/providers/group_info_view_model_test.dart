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
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/providers/group_info_view_model.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';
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
  });
}
