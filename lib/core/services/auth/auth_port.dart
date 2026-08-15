import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';

/// core 消费认证能力的**抽象端口**（依赖反转，2026-08-15 A 类解耦 Step 2）。
///
/// core 的 grpc/push/reconnect/external_query 需要认证状态与 token 生命周期，
/// 但完整鉴权业务（[AuthNotifier] / [TokenService] / [AuthRepository]）属于
/// feature/auth。本接口让 core **面向接口**消费，feature/auth 实现注入，
/// 消除 core→feature 反向依赖。
///
/// **实现**：`feature/auth` 的 [AuthPortBridge] 实现本接口，并在应用启动时
/// override [authPortProvider]（见 `main.dart`）。
abstract class AuthPort {
  /// 当前认证状态（`ref.read` 判断用，如断连补偿守卫）。
  AuthStatus get authStatus;

  /// 认证状态变化流（`ref.listen`/`watch` 响应式，如 active_chat_registry 触发
  /// 重建、auth_listenable 通知 GoRouter redirect）。
  Stream<AuthStatus> get authStatusStream;

  /// 检查 Token 有效性（启动 / 前台恢复触发，内部刷新或置未登录）。
  Future<void> checkAuth();

  /// 服务端 LOGOUT push 触发强制登出（sendLogoutRpc=false）。
  Future<void> onTokenInvalid();

  /// gRPC 未授权（1001/110x）拦截触发：自动刷新 → 失败才登出并重试一次。
  Future<void> handleTokenInvalid();

  /// 当前 token（gRPC 拦截器重试时回填）。
  String? getToken();

  /// 当前用户 id（日志 / 跨用户缓存 identity）。
  int? getCurrentUserId();
}

/// [AuthPort] 注入点。
///
/// build 抛 [UnimplementedError]：必须由应用启动处（`main.dart`）override 为
/// feature/auth 的 [AuthPortBridge]。core 一律经 [authPortProvider] 消费认证，
/// 不再 import feature/auth。
final authPortProvider = Provider<AuthPort>((ref) {
  throw UnimplementedError(
    'AuthPort 未注入：请在应用启动时 override authPortProvider 为 AuthPortBridge',
  );
});

/// 认证状态变化流（响应式）。
///
/// core 文件需要「登录态变化触发重建/通知」（active_chat_registry 跨用户清空、
/// auth_listenable 通知 GoRouter、external_query 换号重建）时，`ref.watch` 此
/// StreamProvider——[AuthPort.authStatusStream] 有新值（登录态变化）时自动 rebuild。
final authStatusStreamPortProvider = StreamProvider<AuthStatus>((ref) {
  return ref.watch(authPortProvider).authStatusStream;
});
