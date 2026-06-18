/// 认证状态枚举
/// 从 auth_guard.dart 抽离，避免循环依赖
enum AuthStatus { authenticated, unauthenticated, unknown }
