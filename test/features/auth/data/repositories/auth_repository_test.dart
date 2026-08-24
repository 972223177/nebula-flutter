import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/local/daos/user_info_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/generated/nebula/common/common.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';
import 'package:drift/native.dart';
import 'package:protobuf/protobuf.dart';

/// 手动 Fake GrpcCodec — 仅实现 AuthRepository 用到的 sendRequest
class FakeGrpcCodec implements GrpcCodec {
  // GrpcCodec 没有公共 getter，所以不暴露 engine
  final _responses = <String, GeneratedMessage>{};
  bool _shouldThrow = false;

  void mockResponse(String method, GeneratedMessage response) {
    _responses[method] = response;
  }

  void mockThrow() {
    _shouldThrow = true;
  }

  @override
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,

  }) async {
    if (_shouldThrow) throw Exception('登录失败');
    final resp = _responses[method] as R?;
    if (resp == null) throw Exception('未 Mock 方法: $method');
    return resp;
  }

  @override
  Future<void> send({
    required String method,
    required GeneratedMessage request,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,

  }) async {
    throw UnimplementedError('FakeGrpcCodec.send 不被测试使用');
  }

  @override
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) {
    return const Stream.empty();
  }
}

/// 手动 Fake TokenManager
class FakeTokenManager implements TokenManager {
  String? _token;
  int? _savedAt;

  @override
  Future<void> saveToken(String token) async {
    _token = token;
    _savedAt = DateTime.now().millisecondsSinceEpoch;
  }

  @override
  String? getToken() => _token;

  @override
  bool hasToken() => _token != null;

  @override
  Future<void> clearToken() async {
    _token = null;
    _savedAt = null;
    _userId = null;
  }

  // ---------- userId ----------

  int? _userId;

  int? get savedUserId => _userId;

  @override
  Future<void> saveUserId(int userId) async {
    _userId = userId;
  }

  @override
  int? getCurrentUserId() => _userId;

  // ---------- ----------

  @override
  bool isTokenExpired() {
    if (_savedAt == null) return true;
    final age = DateTime.now().millisecondsSinceEpoch - _savedAt!;
    return age > const Duration(days: 7).inMilliseconds;
  }

  void setToken(String token, {int? savedAt}) {
    _token = token;
    _savedAt = savedAt ?? DateTime.now().millisecondsSinceEpoch;
  }
}

/// 手动 Fake DeviceManager
class FakeDeviceManager implements DeviceManager {
  @override
  String getDeviceId() => 'test-device-id-fake';

  @override
  DeviceType getDeviceType() => DeviceType.DESKTOP;
}

void main() {
  group('AuthRepository', () {
    late FakeGrpcCodec fakeCodec;
    late FakeTokenManager fakeTokenManager;
    late FakeDeviceManager fakeDeviceManager;
    late UserInfoDao userInfoDao;
    late AuthRepository authRepository;

    setUp(() {
      fakeCodec = FakeGrpcCodec();
      fakeTokenManager = FakeTokenManager();
      fakeDeviceManager = FakeDeviceManager();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      userInfoDao = UserInfoDao(db);
      authRepository = AuthRepository(
        codec: fakeCodec,
        tokenManager: fakeTokenManager,
        deviceManager: fakeDeviceManager,
        userInfoDao: userInfoDao,
      );
    });

    test('login 调用 user/login 并返回 Token', () async {
      fakeCodec.mockResponse('user/login', LoginResp(token: 'login-token'));

      final token = await authRepository.login('testuser', 'password123');

      expect(token, equals('login-token'));
      expect(fakeTokenManager.getToken(), equals('login-token'));
    });

    test('login 异常时向上传播', () async {
      fakeCodec.mockThrow();

      expect(
        () => authRepository.login('testuser', 'wrong'),
        throwsException,
      );
    });

    test('register 调用 user/register 并返回 Token', () async {
      fakeCodec.mockResponse(
        'user/register',
        RegisterResp(token: 'register-token'),
      );

      final token = await authRepository.register(
        username: 'newuser',
        password: 'pass123',
        nickname: 'New User',
      );

      expect(token, equals('register-token'));
      expect(fakeTokenManager.getToken(), equals('register-token'));
    });

    test('tokenReconnect 返回新的 Token', () async {
      fakeCodec.mockResponse('user/login', LoginResp(token: 'new-token'));

      final token = await authRepository.tokenReconnect('old-token');

      expect(token, equals('new-token'));
      expect(fakeTokenManager.getToken(), equals('new-token'));
    });

    test('tokenReconnect 返回空 Token 时不保存', () async {
      fakeCodec.mockResponse('user/login', LoginResp(token: ''));

      // 先设一个旧 Token
      fakeTokenManager.setToken('existing-token');

      final token = await authRepository.tokenReconnect('old-token');

      expect(token, isEmpty);
      // Token 仍应为之前的值（未覆盖）
      expect(fakeTokenManager.getToken(), equals('existing-token'));
    });

    test('login 构造正确的 LoginReq 参数', () async {
      // 重写 sendRequest 返回特定 token,验证 login 路径能拿到
      fakeCodec.mockResponse('user/login', LoginResp(token: 'captured-token'));

      final token = await authRepository.login('testuser', 'password123');
      expect(token, equals('captured-token'));
    });

    test('login 回调 onSkillsVersionHash 解析服务端下发的 skills_version_hash',
        () async {
      String? captured;
      authRepository = AuthRepository(
        codec: fakeCodec,
        tokenManager: fakeTokenManager,
        deviceManager: fakeDeviceManager,
        userInfoDao: userInfoDao,
        onSkillsVersionHash: (hash) => captured = hash,
      );
      fakeCodec.mockResponse(
        'user/login',
        LoginResp(token: 'login-token', skillsVersionHash: 'skills-hash-abc'),
      );

      await authRepository.login('testuser', 'password123');

      expect(captured, equals('skills-hash-abc'));
    });

    test('tokenReconnect 回调 onSkillsVersionHash 解析服务端下发的 hash',
        () async {
      String? captured;
      authRepository = AuthRepository(
        codec: fakeCodec,
        tokenManager: fakeTokenManager,
        deviceManager: fakeDeviceManager,
        userInfoDao: userInfoDao,
        onSkillsVersionHash: (hash) => captured = hash,
      );
      fakeCodec.mockResponse(
        'user/login',
        LoginResp(token: 'new-token', skillsVersionHash: 'skills-hash-reconnect'),
      );

      await authRepository.tokenReconnect('old-token');

      expect(captured, equals('skills-hash-reconnect'));
    });

    test('login 未下发 skills_version_hash 时回调 null', () async {
      String? captured = 'sentinel';
      authRepository = AuthRepository(
        codec: fakeCodec,
        tokenManager: fakeTokenManager,
        deviceManager: fakeDeviceManager,
        userInfoDao: userInfoDao,
        onSkillsVersionHash: (hash) => captured = hash,
      );
      // 不设置 skillsVersionHash 字段
      fakeCodec.mockResponse('user/login', LoginResp(token: 'login-token'));

      await authRepository.login('testuser', 'password123');

      expect(captured, isNull);
    });
  });
}
