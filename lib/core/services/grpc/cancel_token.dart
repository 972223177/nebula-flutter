import 'dart:async';

/// 只读的取消令牌视图，不暴露 [cancel] 方法。
///
/// 业务层（Notifier、Repository、GrpcCodec）应使用此接口类型接收 token，
/// 确保不会误调 [cancel]。唯一有权调用 [cancel] 的是 [CancelScope] 内部。
///
/// 手动场景（model_download 等）仍需 [CancelToken] 以调用 [cancel]。
abstract class ReadOnlyCancelToken {
  /// 是否已取消。
  bool get isCancelled;

  /// 等待取消信号。
  /// PendingPool 层通过 `.then()` 监听，cancel 后清理 Completer。
  Future<void> get whenCancel;
}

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
///     final resp = await repo.login(u, p, cancelToken: cancelToken);
///   }
/// }
/// ```
///
/// 优势：build 入口自动创建新 token + 注册 dispose，
/// 业务方法零样板，页面离开自动取消在途请求。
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
/// cancel 后 [PendingPool] 以 [GrpcErrorCode.requestCancelled] 完成对应 completer，
/// Future 被 resolve，调用方通过 `token.isCancelled` 守卫跳过结果处理。
class CancelToken implements ReadOnlyCancelToken {
  final _completer = Completer<void>();

  /// 是否已取消。
  @override
  bool get isCancelled => _completer.isCompleted;

  /// 等待取消信号。
  /// PendingPool 层通过 `.then()` 监听，cancel 后清理 Completer。
  ///
  /// 此 future 本身永不抛错（cancel 路径是 complete()，不会 error）。
  /// 调用方注册 `.then(...)` 回调时仍应自行 try-catch + unhandled error 防护，
  /// 避免回调内异常向上冒泡到 PendingPool 调用方。
  @override
  Future<void> get whenCancel => _completer.future;

  /// 取消所有关联请求。
  /// 幂等：多次调用安全。
  void cancel() {
    if (_completer.isCompleted) return;
    _completer.complete();
  }
}
