import 'dart:async';

/// 请求取消令牌。
///
/// ## 推荐用法：通过 [CancelScope] mixin 接入 Notifier
///
/// ```dart
/// class LoginNotifier extends Notifier<LoginPageState>
///     with CancelScope<LoginPageState> {
///   @override
///   LoginPageState scopedBuild() => const LoginPageIdle();
///
///   Future<void> login(String u, String p) async {
///     // 直接用 mixin 暴露的 cancelToken：build 重建/Notifier dispose 时自动 cancel
///     final token = await repo.login(u, p, cancelToken: cancelToken);
///   }
/// }
/// ```
///
/// 优势：build 入口自动作废旧 token + 创建新 token + 注册 dispose，
/// 业务方法零样板，rebuild/离开页面无需手动 cancel。
///
/// ## 手动用法（不推荐，特殊场景使用）
///
/// ```dart
/// final token = CancelToken();
/// ref.onDispose(() => token.cancel());
/// await repo.xxx(cancelToken: token);
/// ```
///
/// 仅在非 Notifier 上下文（如裸 Future、Isolate 边界）需要自管生命周期时使用。
///
/// ## 取消机制
///
/// cancel 后 [PendingPool] 移除对应 Completer（不 complete），
/// future 永不 resolve。已 dispose 的 ViewModel 无人 await —— 零代码成本。
class CancelToken {
  final _completer = Completer<void>();

  /// 是否已取消。
  bool get isCancelled => _completer.isCompleted;

  /// 等待取消信号。
  /// PendingPool 层通过 `.then()` 监听，cancel 后清理 Completer。
  ///
  /// 此 future 本身永不抛错（cancel 路径是 complete()，不会 error）。
  /// 调用方注册 `.then(...)` 回调时仍应自行 try-catch + unhandled error 防护，
  /// 避免回调内异常向上冒泡到 PendingPool 调用方。
  Future<void> get whenCancel => _completer.future;

  /// 取消所有关联请求。
  /// 幂等：多次调用安全。
  void cancel() {
    if (_completer.isCompleted) return;
    _completer.complete();
  }
}
