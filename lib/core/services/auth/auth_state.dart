/// 全局认证状态（仅关注"是否已登录"，不关心页面级错误）。
///
/// 2026-08-15 从 `features/auth/providers/auth_provider.dart` 下沉至 core：
/// 被 core 数据/基础设施层（grpc/push/reconnect/active_chat_registry）与 feature
/// UI 跨层消费的纯类型，下沉消除 core→feature 反向依赖。无任何依赖。
sealed class AuthState {
  const AuthState();
}

class AuthInitial extends AuthState {
  const AuthInitial();
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated();
}

class AuthAuthenticated extends AuthState {
  const AuthAuthenticated();
}
