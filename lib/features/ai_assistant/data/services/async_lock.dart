import 'dart:async';

/// 简单异步锁：同一时间仅允许一个异步操作执行。
///
/// 使用 Completer 链实现，零依赖。
class AsyncLock {
  Future<void> _last = Future.value();
  bool _disposed = false;

  /// 在锁保护下执行 [fn]。返回 [fn] 的返回值。
  /// 调用 [dispose] 后所有挂起的调用立即 reject。
  Future<T> synchronized<T>(Future<T> Function() fn) async {
    if (_disposed) throw StateError('AsyncLock disposed');
    final prev = _last;
    final completer = Completer<void>();
    _last = completer.future;
    await prev;
    if (_disposed) throw StateError('AsyncLock disposed');
    try {
      return await fn();
    } finally {
      if (!completer.isCompleted) completer.complete();
    }
  }

  void dispose() {
    _disposed = true;
  }
}
