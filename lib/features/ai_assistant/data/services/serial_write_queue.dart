import 'dart:async';

/// SP 串行写入队列：保证对同一 key 的写入操作按顺序执行。
class SerialWriteQueue {
  final _controller = StreamController<void Function()>();
  late final StreamSubscription<void Function()> _sub;
  bool _disposed = false;

  SerialWriteQueue() {
    _sub = _controller.stream.listen((task) => task());
  }

  /// 将 [task] 加入队列，返回其完成后的 Future。
  Future<T> add<T>(Future<T> Function() task) async {
    if (_disposed) throw StateError('SerialWriteQueue disposed');
    final completer = Completer<T>();
    _controller.add(() async {
      try {
        final result = await task();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void dispose() {
    _disposed = true;
    _sub.cancel();
    _controller.close();
  }
}
