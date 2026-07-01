import 'dart:async';

/// 请求取消令牌。
///
/// 使用方法：
/// 1. ViewModel 中 `late final _token = CancelToken()`。
/// 2. `ref.onDispose(() => _token.cancel())`。
/// 3. 调用 `repo.xxx(cancelToken: _token)` 自动透传到 PendingPool。
///
/// cancel 后 PendingPool 移除对应 Completer（不 complete），
/// future 永不 resolve。ViewModel 已 dispose，无人等待 —— 零代码成本。
class CancelToken {
  final _completer = Completer<void>();

  /// 是否已取消。
  bool get isCancelled => _completer.isCompleted;

  /// 等待取消信号。
  /// PendingPool 层通过 `.then()` 监听，cancel 后清理 Completer。
  Future<void> get whenCancel => _completer.future;

  /// 取消所有关联请求。
  void cancel() {
    if (_completer.isCompleted) return;
    _completer.complete();
  }
}
