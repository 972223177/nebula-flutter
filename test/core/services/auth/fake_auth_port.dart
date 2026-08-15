// ignore_for_file: prefer_initializing_formals — status 是公开命名参数、_status 是
// 私有字段，不能直接用 this._status（会改变调用方参数名），保持 status→_status 映射。
import 'dart:async';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/auth_port.dart';

/// 测试用 [AuthPort] fake。
///
/// A 类解耦 Step 2 后，core 消费 [authPortProvider]（依赖反转）；测试若用
/// [ProviderContainer] 未 override [authPortProvider]，会抛 UnimplementedError。
/// 各测试 override 本 fake 即可（可配置状态 / 记录调用 / 指定 userId/token）。
class FakeAuthPort implements AuthPort {
  FakeAuthPort({
    AuthStatus status = AuthStatus.authenticated,
    this.currentUserId = 1,
    this.token = 'fake-token',
  }) : _status = status;

  AuthStatus _status;

  /// 供测试配置当前用户 id / token（默认 1 / 'fake-token'）。
  final int currentUserId;
  final String token;

  final _statusCtrl = StreamController<AuthStatus>.broadcast();

  int checkAuthCalls = 0;
  int onTokenInvalidCalls = 0;
  int handleTokenInvalidCalls = 0;

  /// 供测试断言当前登录态。
  AuthStatus get currentStatus => _status;

  void setStatus(AuthStatus s) {
    _status = s;
    _statusCtrl.add(s);
  }

  @override
  AuthStatus get authStatus => _status;

  @override
  Stream<AuthStatus> get authStatusStream => _statusCtrl.stream;

  @override
  Future<void> checkAuth() async => checkAuthCalls++;

  @override
  Future<void> onTokenInvalid() async => onTokenInvalidCalls++;

  @override
  Future<void> handleTokenInvalid() async => handleTokenInvalidCalls++;

  @override
  String? getToken() => token;

  @override
  int? getCurrentUserId() => currentUserId;

  void dispose() => _statusCtrl.close();
}
