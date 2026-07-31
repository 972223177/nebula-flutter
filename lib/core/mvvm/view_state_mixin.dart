import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/mvvm/view_state.dart';

/// BuildContext 扩展，根据 ViewState 渲染对应 UI。
extension ViewStateBuildX on BuildContext {
  /// 根据 [state] 渲染对应 Widget。
  ///
  /// 用法：
  /// ```dart
  /// context.buildByState(state,
  ///   onSuccess: (data) => Text('$data'),
  ///   onError: (msg) => Text('错误: $msg'),
  /// )
  /// ```
  Widget buildByState<T>(
    ViewState<T> state, {
    required Widget Function(T data) onSuccess,
    Widget Function()? onLoading,
    Widget Function(String message)? onError,
    Widget Function()? onEmpty,
    Widget Function()? onIdle,
  }) {
    return switch (state) {
      ViewStateIdle() => onIdle?.call() ?? const SizedBox.shrink(),
      ViewStateLoading() => onLoading?.call() ?? _buildLoading(),
      ViewStateSuccess(data: final data) => onSuccess(data),
      ViewStateError(message: final message) =>
        onError?.call(message) ?? _buildError(message),
      ViewStateEmpty() =>
        onEmpty?.call() ?? const Center(child: Text('暂无数据')),
    };
  }

  Widget _buildLoading() {
    final scheme = Theme.of(this).colorScheme;
    return Center(
      child: CircularProgressIndicator(
        color: scheme.primary,
        strokeWidth: 2.5,
      ),
    );
  }

  Widget _buildError(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline,
                size: 48, color: Theme.of(this).colorScheme.error),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
