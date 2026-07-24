import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'grpc/fakes/fake_grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/services/user_info_service.dart';
import 'package:protobuf/protobuf.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 不连真引擎,仅拦截 userBatchGet 返回构造好的响应,并记录调用次数。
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

  int userBatchGetCalls = 0;
  final Map<int, UserBrief> userMap = {};

  @override
  Future<R>
  sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    if (method == ApiMethods.userBatchGet) {
      userBatchGetCalls++;
      final uids = (request as BatchIdRequest).uids
          .map((u) => u.toInt())
          .toList();
      final users = uids
          .map(
            (uid) =>
                userMap[uid] ??
                UserBrief(
                  uid: Int64(uid),
                  username: 'u$uid',
                  displayName: 'Name$uid',
                  avatarUrl: 'http://a/$uid',
                ),
          )
          .toList();
      // ignore: unnecessary_cast
      return BatchGetUserResp(users: users) as R;
    }
    return fromBuffer([]);
  }
}

class _FakeEngine extends FakeGrpcCaller {
  _FakeEngine();
}

UserInfoService _buildService(AppDatabase db, _FakeCodec codec) =>
    UserInfoService(
      codec: codec,
      userInfoDao: db.userInfoDao,
      clock: serverClock,
    );

void main() {
  group('UserInfoService', () {
    late AppDatabase db;
    late _FakeCodec codec;
    late UserInfoService service;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      codec = _FakeCodec();
      service = _buildService(db, codec);
    });

    tearDown(() async {
      await db.close();
    });

    test('resolve 缓存未命中 → 走网络并写回;二次命中 → 仅本地不重复网络', () async {
      final first = await service.resolve(1);
      expect(codec.userBatchGetCalls, equals(1));
      expect(first?.uid, equals(1));
      expect(first?.displayName, equals('Name1'));

      // 二次 resolve:updatedAt 为当前时间,在 TTL 内,应命中本地
      final second = await service.resolve(1);
      expect(codec.userBatchGetCalls, equals(1), reason: '二次命中不应再发网络');
      expect(second?.uid, equals(1));
    });

    test('resolveAll 多个 uid → 仅 1 次网络请求并全部返回', () async {
      final map = await service.resolveAll([1, 2, 3]);
      expect(
        codec.userBatchGetCalls,
        equals(1),
        reason: '应合并为 1 次 userBatchGet',
      );
      expect(map.keys.toSet(), equals({1, 2, 3}));
      expect(map[2]?.displayName, equals('Name2'));
    });

    test('并发 resolve 同 uid → in-flight 去重,仅 1 次网络', () async {
      final results = await Future.wait([
        service.resolve(9),
        service.resolve(9),
        service.resolve(9),
      ]);
      expect(codec.userBatchGetCalls, equals(1));
      expect(results.where((m) => m?.uid == 9).length, equals(3));
    });

    test('TTL 过期 → resolve 重新拉取网络', () async {
      // 预置一条很旧的记录(updatedAt=0),视为过期
      await db.userInfoDao.upsert(
        const UserInfoModel(uid: 7, username: 'old', updatedAt: 0),
      );
      final m = await service.resolve(7);
      expect(codec.userBatchGetCalls, equals(1), reason: '过期应重新拉取');
      expect(m?.displayName, equals('Name7'));
    });

    test('refresh 强制刷新 → 即使本地新鲜也走网络', () async {
      await service.resolve(1); // 首次网络
      expect(codec.userBatchGetCalls, equals(1));
      await service.refresh(1); // 强制再次网络
      expect(codec.userBatchGetCalls, equals(2));
    });

    test('resolve 的网络结果写回 dao,下游 findByUid 可命中', () async {
      await service.resolve(1);
      final fromDb = await db.userInfoDao.findByUid(1);
      expect(fromDb, isNotNull);
      expect(fromDb?.displayName, equals('Name1'));
      expect(fromDb?.avatarUrl, equals('http://a/1'));
    });
  });
}
