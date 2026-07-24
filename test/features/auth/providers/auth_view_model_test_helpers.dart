import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart';
import 'package:protobuf/protobuf.dart';
import 'package:nebula_flutter/generated/nebula/common/common.pbenum.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/local/daos/user_info_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';
import 'package:nebula_flutter/features/auth/data/repositories/auth_repository.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';
import 'package:nebula_flutter/features/auth/providers/register_view_model.dart';

/// 手动 Fake GrpcCodec —— 仅用于满足 AuthRepository 构造，ViewModel 测试不触发真实请求。
class FakeGrpcCodec implements GrpcCodec {
  @override
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async =>
      throw UnimplementedError('FakeGrpcCodec 在 ViewModel 测试中不被使用');

  @override
  Future<void> send({
    required String method,
    required GeneratedMessage request,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async =>
      throw UnimplementedError();

  @override
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) =>
      const Stream.empty();
}

/// 手动 Fake TokenManager（满足 AuthRepository 构造，不被调用）。
class FakeTokenManager implements TokenManager {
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
  @override
  int? getCurrentUserId() => null;
}

/// 手动 Fake DeviceManager（满足 AuthRepository 构造）。
class FakeDeviceManager implements DeviceManager {
  @override
  String getDeviceId() => 'fake-device-id';
  @override
  DeviceType getDeviceType() => DeviceType.DESKTOP;
}

/// 受控的 AuthRepository：login/register 由 Completer 控制完成时机，并记录调用次数。
/// 用于验证「连续点击只发一次请求」与「链路期间保持 Loading」。
class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository()
      : super(
          codec: FakeGrpcCodec(),
          tokenManager: FakeTokenManager(),
          deviceManager: FakeDeviceManager(),
          userInfoDao: UserInfoDao(AppDatabase.forTesting(NativeDatabase.memory())),
        );

  int loginCallCount = 0;
  int registerCallCount = 0;
  final Completer<String> loginCompleter = Completer<String>();
  final Completer<String> registerCompleter = Completer<String>();

  @override
  Future<String> login(String username, String password, {CancelToken? cancelToken}) async {
    loginCallCount++;
    return loginCompleter.future;
  }

  @override
  Future<String> register({
    required String username,
    required String password,
    required String nickname,
    CancelToken? cancelToken,
  }) async {
    registerCallCount++;
    return registerCompleter.future;
  }
}

/// 受控的 AuthNotifier：markAuthenticated 由 Completer 控制完成时机，并记录调用次数。
class FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthInitial();

  int markCallCount = 0;
  final Completer<void> markCompleter = Completer<void>();

  @override
  Future<void> markAuthenticated({required String token}) async {
    markCallCount++;
    await markCompleter.future;
  }
}

/// 持有 FakeAuthNotifier 引用（通过 overrideWith 闭包注入），便于测试控制其完成时机。
class AuthNotifierHolder {
  FakeAuthNotifier? _auth;
  FakeAuthNotifier get auth => _auth!;
  int get markCallCount => auth.markCallCount;
  void completeMark() => auth.markCompleter.complete();
}

/// 构造带受控 fake 依赖的 [ProviderContainer]。
///
/// [FakeAuthRepository] 与 [FakeAuthNotifier] 的完成时机分别由
/// `repo.loginCompleter` / `repo.registerCompleter` 与 `auth.completeMark()` 控制。
({ProviderContainer container, FakeAuthRepository repo, AuthNotifierHolder auth}) buildContainer() {
  // 多个测试用例各自创建内存数据库，静默 drift 的「multiple databases」警告。
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final repo = FakeAuthRepository();
  final holder = AuthNotifierHolder();
  final container = ProviderContainer(overrides: [
    authRepositoryProvider.overrideWithValue(repo),
    authNotifierProvider.overrideWith(() {
      holder._auth = FakeAuthNotifier();
      return holder._auth!;
    }),
  ]);
  // 保持 autoDispose provider 存活（测试中无 UI watch，否则会在 await 间隙被 dispose）。
  container.listen(loginViewModelProvider, (_, _) {});
  container.listen(registerViewModelProvider, (_, _) {});
  return (container: container, repo: repo, auth: holder);
}
