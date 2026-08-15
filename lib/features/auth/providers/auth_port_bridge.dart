import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';

/// [AuthPort] 的 feature/auth 实现（依赖反转，2026-08-15 A 类 Step 2）。
///
/// 委托 [AuthNotifier]（checkAuth/onTokenInvalid）、[TokenService]
/// （handleTokenInvalid）、[TokenManager]（getToken/getCurrentUserId）与
/// [authStatusProvider]（状态流）。在 `main.dart` 创建容器时 override
/// [authPortProvider] 注入。
class AuthPortBridge implements AuthPort {
  AuthPortBridge(this._ref) {
    // 订阅认证状态变化 → 转成 Stream（供 core 响应式消费）。
    _ref.listen(authStatusProvider, (_, s) => _statusCtrl.add(s));
  }

  final Ref _ref;
  final _statusCtrl = StreamController<AuthStatus>.broadcast();

  @override
  AuthStatus get authStatus => _ref.read(authStatusProvider);

  @override
  Stream<AuthStatus> get authStatusStream => _statusCtrl.stream;

  @override
  Future<void> checkAuth() => _ref.read(authNotifierProvider.notifier).checkAuth();

  @override
  Future<void> onTokenInvalid() =>
      _ref.read(authNotifierProvider.notifier).onTokenInvalid();

  @override
  Future<void> handleTokenInvalid() =>
      _ref.read(tokenServiceProvider.notifier).handleTokenInvalid();

  @override
  String? getToken() => _ref.read(tokenManagerProvider).getToken();

  @override
  int? getCurrentUserId() => _ref.read(tokenManagerProvider).getCurrentUserId();

  void dispose() => _statusCtrl.close();
}
