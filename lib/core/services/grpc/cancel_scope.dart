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
///
/// ## rebuild 语义
///
/// build() 因 ref.watch 依赖变化而重建时，入口先 cancel 旧 token
/// （避免旧异步方法继续持有已失效 token 写 state），再创建新生命周期 token。
/// 旧 token 对应的 completer 由 [PendingPool.register] 以
/// [GrpcErrorCode.requestCancelled] 完成，调用方的 `await` 链继续执行，
/// 经 `token.isCancelled` 守卫跳过结果处理，不会永久挂起。
mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;

  /// 当前作用域内的 CancelToken。
  CancelToken get cancelToken => _cancelToken!;

  /// mixin 接管 build()，自动完成 token 创建/销毁。
  ///
  /// 重建语义：build() 因 ref.watch 依赖变化而重建时，入口先 cancel 旧 token
  /// （避免旧异步方法继续持有已失效 token 写 state），再创建新生命周期 token。
  /// ref.onDispose 注册的回调在 Riverpod 3.x 中由框架在下次 build 前自动清理，
  /// 不会累积（旧版 `DisposeOnce` 模式已 revert，见 b38f317）。
  @override
  T build() {
    _cancelToken?.cancel();
    final newToken = CancelToken();
    _cancelToken = newToken;
    // 闭包捕获 newToken 而非字段：即使字段后续被替换，本回调仍 cancel 当前 build 周期对应的 token
    ref.onDispose(() => newToken.cancel());
    return scopedBuild();
  }

  /// 子类实现，替代原 [Notifier.build]。
  T scopedBuild();
}
