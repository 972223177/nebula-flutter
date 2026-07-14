import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/daos/user_info_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:drift/native.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super(getToken: () => null);
}

class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => null;
  @override
  String? getToken() => null;
  @override
  bool hasToken() => false;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

void main() {
  group('AuthRepository', () {
    late AuthRepository repo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = AuthRepository(
        codec: GrpcCodec(
          _FakeEngine(),
          unauthorizedHandler: GrpcUnauthorizedHandler(
            _FakeEngine(),
            refresh: () async {},
            getToken: () => null,
          ),
        ),
        tokenManager: _FakeTokenManager(),
        deviceManager: DeviceManager(await SharedPreferences.getInstance()),
        userInfoDao: UserInfoDao(db),
      );
    });

    test('应正确构造', () {
      expect(repo, isA<AuthRepository>());
    });

    test('login 方法签名存在', () {
      expect(repo.login, isA<Function>());
    });

    test('register 方法签名存在', () {
      expect(repo.register, isA<Function>());
    });
  });
}
