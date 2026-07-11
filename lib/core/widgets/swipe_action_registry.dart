import 'package:flutter/material.dart';

/// 单 tile 侧滑控制器：暴露给全局注册表，避免 GlobalKey。
class SwipeActionController {
  final Object owner; // 持有者（State），用于 identical 比较
  final VoidCallback open;
  VoidCallback? _closeRef; // 可置空的安全引用
  double progress = 0;
  bool _disposed = false;

  SwipeActionController({
    required this.owner,
    required this.open,
    required VoidCallback close,
  }) : _closeRef = close;

  void close() {
    if (_disposed) return;
    _closeRef?.call();
  }

  void dispose() {
    _disposed = true;
    _closeRef = null;
    if (identical(SwipeActionRegistry._current, this)) {
      SwipeActionRegistry._current = null;
    }
  }
}

/// 全局注册表：当前打开的 swipable。
/// 列表滚动 / 外部点击时调用 [closeAll]。
class SwipeActionRegistry {
  static SwipeActionController? _current;

  static SwipeActionController? get current => _current;

  static void setCurrent(SwipeActionController c) {
    if (identical(_current, c)) return;
    _current?.close();
    _current = c;
  }

  static void closeAll() {
    // 仅当有打开项才操作（短路），避免无谓的 animateTo（1.10）。
    if (_current == null) return;
    _current!.close();
    _current = null;
  }
}
