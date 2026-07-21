import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../error/app_exceptions.dart';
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
///
/// ## withCancel — 自动处理取消
///
/// 使用 [withCancel] 包裹异步操作，[CancelledException] 在 scope 边界自动捕获，
/// 消除 `if (token.isCancelled) return` 和 `on CancelledException` 等样板代码：
///
/// ```dart
/// Future<void> loadData() => withCancel((token) async {
///   state = Loaded(await repo.fetch(cancelToken: token));
/// });
/// ```
///
/// 取消时 `withCancel` 返回 null（或静默结束），不向上抛异常，notifier 不会
/// 因取消而误写 Error state。
mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;

  /// 当前生命周期的 CancelToken。
  ///
  /// 取消由本 mixin 在 dispose 时自动触发，一般无需外部调用 `cancel()`。
  /// 如有特殊取消需求（如用户点击取消按钮），可直接调用。
  CancelToken get cancelToken => _cancelToken!;

  /// 在当前生命周期内执行 [block]，[CancelledException] 在 scope 边界自动捕获。
  ///
  /// [block] 的参数 [token] 与 [cancelToken] 相同，绑定的是同一个生命周期，
  /// 无需手动捕获。取消时静默返回 null，不向上抛异常。
  ///
  /// 等价于 Kotlin 的 `coroutineScope { ... }`——scope 内 throw 的取消异常
  /// 在边界被吞掉，业务层只需处理真实错误。
  ///
  /// ## 返回值的两个版本
  ///
  /// - `withCancel(block)`：用于 `Future<void>` 方法，scope 内无需返回值。
  ///   取消时静默结束，调用方无需处理。
  ///
  /// - `withCancelOrNull(block)`：用于有返回值的方法，scope 返回结果。
  ///   取消时返回 null，调用方需处理 null。
  Future<void> withCancel(Future<void> Function(CancelToken token) block) async {
    final token = _cancelToken!;
    try {
      await block(token);
    } on CancelledException {
      // 静默吞掉，scope 边界自动处理
    }
  }

  /// 带有返回值的取消安全作用域，取消时返回 null。
  ///
  /// 用于有返回值的方法（如 `Future<CreateGroupResp?>`），取消时返回 null
  /// 而非向上抛异常。调用方通过 null 判断是否被取消。
  ///
  /// ```dart
  /// Future<CreateGroupResp?> create(...) => withCancelOrNull((token) async {
  ///   return await repo.create(cancelToken: token);
  /// });
  /// ```
  Future<R?> withCancelOrNull<R>(Future<R?> Function(CancelToken token) block) async {
    final token = _cancelToken!;
    try {
      return await block(token);
    } on CancelledException {
      return null;
    }
  }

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
