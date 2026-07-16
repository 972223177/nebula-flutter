import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cancel_token.dart';

/// 取消作用域 mixin，供 [Notifier] 使用。
///
/// 自动接管 `build()`：创建新生命周期 token → 注册 dispose。
/// 子类只需实现 [scopedBuild]，零样板代码。
///
/// ```dart
/// class LoginNotifier extends Notifier<LoginPageState> with CancelScope<LoginPageState> {
///   @override
///   LoginPageState scopedBuild() => const LoginPageIdle();
///
///   Future<void> login(String u, String p) async {
///     final resp = await repo.login(u, p, cancelToken: cancelToken);
///   }
/// }
/// ```
///
/// ## 取消时机
///
/// cancelToken **仅在 dispose 时取消**，rebuild 时不会取消旧 token。
///
/// 这与 .NET CancellationToken、Dio CancelToken 等行业标准一致——取消只关联
/// 生命周期（widget/notifier 销毁），不因 rebuild 中断在途请求。
///
/// rebuild 后旧请求正常完成，数据由新请求自然覆盖（或从 SSOT 层读取最新值）。
/// 旧 token 对应的 completer 在 PendingPool 中等待响应正常到达后 complete，
/// 不会永久挂起。
mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;

  /// 当前生命周期的 CancelToken。
  ///
  /// 取消由本 mixin 在 dispose 时自动触发，一般无需外部调用 `cancel()`。
  /// 如有特殊取消需求（如用户点击取消按钮），可直接调用。
  CancelToken get cancelToken => _cancelToken!;

  /// mixin 接管 build()，自动完成 token 创建和 dispose 注册。
  ///
  /// 每次 build 创建新 token，**不取消**旧 token——取消仅发生在 dispose 时。
  /// ref.onDispose 注册的回调在 Riverpod 3.x 中由框架在下次 build 前自动清理，
  /// 不会累积（旧版 `DisposeOnce` 模式已 revert，见 b38f317）。
  @override
  T build() {
    _cancelToken = CancelToken();
    // 闭包捕获 _cancelToken 字段而非局部 newToken：字段在 dispose 时可能已被
    // 后续 build 覆盖，但 dispose 时最后一次 build 的 token 即当前有效 token，
    // 取消它对已在途的旧请求无害（它们绑定的是之前的 token，未被取消）。
    ref.onDispose(() => _cancelToken?.cancel());
    return scopedBuild();
  }

  /// 子类实现，替代原 [Notifier.build]。
  T scopedBuild();
}
