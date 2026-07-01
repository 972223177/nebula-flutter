import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cancel_token.dart';

/// 取消作用域 mixin，供 [Notifier] 使用。
///
/// 用法：`build()` 开头调用 `initScope()`，之后通过 `cancelToken` 获取
/// 生命周期 token 并透传到 Repository 层。
///
/// ```dart
/// class LoginNotifier extends Notifier<LoginPageState> with CancelScope {
///   @override
///   LoginPageState build() {
///     initScope();
///     return const LoginPageIdle();
///   }
///
///   Future<void> login(String u, String p) async {
///     final token = await repo.login(u, p, cancelToken: cancelToken);
///   }
/// }
/// ```
mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;

  /// 当前作用域内的 CancelToken，initScope() 后有效。
  CancelToken get cancelToken => _cancelToken!;

  /// 在 [build] 开头调用一次。
  ///
  /// 作废旧 token（invalidate 重建时）→ 创建新生命周期的 token →
  /// 注册 `ref.onDispose(() => cancel)`，页面离开时自动取消所有请求。
  void initScope() {
    _cancelToken?.cancel();
    _cancelToken = CancelToken();
    ref.onDispose(() => _cancelToken?.cancel());
  }
}
