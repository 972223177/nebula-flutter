import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cancel_token.dart';

/// 取消作用域 mixin，供 [Notifier] 使用。
///
/// 自动接管 `build()`：作废旧 token → 创建新生命周期 token → 注册 dispose。
/// 子类只需实现 [scopedBuild]，零样板代码。
///
/// ```dart
/// class LoginNotifier extends Notifier<LoginPageState> with CancelScope<LoginPageState> {
///   @override
///   LoginPageState scopedBuild() => const LoginPageIdle();
///
///   Future<void> login(String u, String p) async {
///     final token = await repo.login(u, p, cancelToken: cancelToken);
///   }
/// }
/// ```
mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;
  bool _disposeRegistered = false;

  /// 当前作用域内的 CancelToken。
  CancelToken get cancelToken => _cancelToken!;

  /// mixin 接管 build()，自动完成 token 创建/销毁。
  ///
  /// 只在首次 build() 注册 ref.onDispose，回调中直接读 _cancelToken 字段
  /// 确保始终拿到当前 token，同时避免每次 rebuild 在 listenerList 重复追加。
  @override
  T build() {
    _cancelToken?.cancel();
    _cancelToken = CancelToken();

    if (!_disposeRegistered) {
      _disposeRegistered = true;
      ref.onDispose(() {
        _cancelToken?.cancel();
        _disposeRegistered = false;
      });
    }

    return scopedBuild();
  }

  /// 子类实现，替代原 [Notifier.build]。
  T scopedBuild();
}
