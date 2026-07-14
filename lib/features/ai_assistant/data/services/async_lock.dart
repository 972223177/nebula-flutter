import 'dart:async';

/// 简单异步锁：同一时间仅允许一个异步操作执行。
///
/// 使用 Completer 链实现，零依赖。
class AsyncLock {
  Future<void> _last = Future.value();
  bool _disposed = false;

  /// 在锁保护下执行 [fn]。返回 [fn] 的返回值。
  /// 调用 [dispose] 后所有挂起的调用立即 reject。
  ///
  /// 关键不变量：每个 caller 离开 synchronized 时都会通过 finally
  /// 完成自己的 [Completer]，唤醒链上所有后续等待者。
  /// 这避免了多 caller 排队 + dispose 导致的锁泄漏（completer 永不 complete）。
  Future<T> synchronized<T>(Future<T> Function() fn) async {
    if (_disposed) throw StateError('AsyncLock disposed');
    final prev = _last;
    final completer = Completer<void>();
    _last = completer.future;
    try {
      await prev;
      if (_disposed) throw StateError('AsyncLock disposed');
      return await fn();
    } finally {
      // 统一释放：无论 fn 抛异常、disposed 检查抛异常、正常返回 → 下一个 caller 醒来
      if (!completer.isCompleted) completer.complete();
    }
  }

  void dispose() {
    _disposed = true;
  }
}
