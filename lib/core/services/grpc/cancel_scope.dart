import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cancel_token.dart';

/// 取消作用域 mixin，供 [Notifier] 使用。
///
/// 自动接管 `build()`：作废旧 token → 创建新生命周期 token → 注册 dispose。
/// 子类只需实现 [scopedBuild]，零样板代码。
///
/// ## 正确的 token 使用方式
///
/// 所有异步方法**必须**在入口处调用一次 [captureToken] 捕获当前 token：
///
/// ```dart
/// Future<void> loadData() async {
///   final token = captureToken();          // ← 捕获
///   await repo.fetch(cancelToken: token);  // ← 传捕获的 token
///   if (token.isCancelled) return;         // ← 用捕获的 token 守卫
///   state = Loaded(data);
/// }
/// ```
///
/// **禁止**在回调中重复调用 [captureToken]：
///
/// ```dart
/// // ❌ 错误：每次回调都捕获一个新 token，rebuild 后守卫失效
/// _sub = stream.listen((_) {
///   if (captureToken().isCancelled) return;
///   state = ...;
/// });
///
/// // ✅ 正确：在订阅前捕获一次，回调中复用
/// final token = captureToken();
/// _sub = stream.listen((_) {
///   if (token.isCancelled) return;
///   state = ...;
/// });
/// ```
///
/// ## rebuild 语义
///
/// build() 因 ref.watch 依赖变化而重建时，入口先 cancel 旧 token
/// （避免旧异步方法继续持有已失效 token 写 state），再创建新生命周期 token。
/// 旧 token 对应的 completer 由 [PendingPool.register][PendingPool.register] 以
/// [GrpcErrorCode.requestCancelled] 完成，调用方的 `await` 链继续执行，
/// 经 `token.isCancelled` 守卫跳过结果处理，不会永久挂起。
mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;

  /// 当前生命周期的 CancelToken。
  ///
  /// ⚠️ **在异步方法/回调中请使用 [captureToken] 而非此 getter。**
  /// getter 每次调用返回当前字段值，Notifier rebuild 后字段被替换，
  /// 旧引用持有的 token 仍然有效（已被 cancel），
  /// 但 getter 返回的已是不再相关的 token。
  /// 详见 [captureToken] 的文档示例。
  CancelToken get cancelToken => _cancelToken!;

  /// 捕获当前生命周期的 CancelToken。
  ///
  /// **每个异步方法/回调闭包在入口处调用一次，后续全部使用捕获的值。**
  /// 方法命名强调"捕获"语义，提醒开发者这是一次性快照。
  ///
  /// ```dart
  /// Future<void> loadData() async {
  ///   final token = captureToken();
  ///   await repo.fetch(cancelToken: token);
  ///   if (token.isCancelled) return;
  ///   state = Loaded(data);
  /// }
  /// ```
  ///
  /// 禁止在回调中重复调用：
  /// ```dart
  /// // ❌ 各次返回不同 token，rebuild 后守卫失效
  /// _sub = stream.listen((_) {
  ///   if (captureToken().isCancelled) return;
  ///   state = ...;
  /// });
  ///
  /// // ✅ 订阅前捕获一次，回调中复用
  /// final token = captureToken();
  /// _sub = stream.listen((_) {
  ///   if (token.isCancelled) return;
  ///   state = ...;
  /// });
  /// ```
  CancelToken captureToken() => _cancelToken!;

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
