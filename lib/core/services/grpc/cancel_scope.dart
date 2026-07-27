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
/// cancelToken **仅在 dispose 时取消**，rebuild（依赖变化触发的重建）时
/// **不会**取消旧 token——这正是本 mixin 与朴素实现的关键差异。
///
/// ### 为什么不能简单地在 onDispose 里 cancel？
///
/// Riverpod 3.x 在 rebuild 时会**先触发上一代理的 `onDispose`、再调用新
/// `build()`**（实测 `disposes` 在 rebuild 后已 +1）。朴素写法：
///
/// ```dart
/// _cancelToken = CancelToken();
/// ref.onDispose(() => _cancelToken?.cancel()); // 闭包捕获字段
/// ```
///
/// 在 rebuild 的 tear-down 阶段，`_cancelToken` 仍是旧 token → 旧在途请求被
/// 取消 → 表现为「加载中瞬间被取消、不报错」（`code=1012 请求已取消`）。
/// 群信息页 `loadGroup` 同步置 `GroupLoading` 即触发此路径。
///
/// ### 本 mixin 的做法
///
/// 把取消**延迟一个 microtask**：rebuild 时新 `build()` 会撤销上一代际的延迟
/// 取消（`_DeferredCancel.cancel()`），在途 token 得以保留；仅当不再有后续
/// `build()`（真正 dispose）时 Timer(Duration.zero) 才执行取消。这与 .NET
/// CancellationToken、Dio CancelToken 等行业标准一致——取消只关联生命周期
/// （widget/notifier 销毁），不因 rebuild 中断在途请求。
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
/// rebuild 与 final dispose 都会经过 `onDispose`，但只有 final dispose 应真正
/// 取消 token。做法：onDispose 时把取消推迟到 microtask；若紧接着本代理再次
/// `build()`（即 rebuild），新 build 会调用 [cancel] 撤销该 Timer(Duration.zero)，使上一
/// 代际的在途 token 保留；若无后续 build（final dispose），Timer(Duration.zero) 执行取消。
class _DeferredCancel {
  final CancelToken _token;
  bool _revoked = false;

  _DeferredCancel(this._token);

  /// 推迟到 microtask 取消；若此前已被 [revoke] 撤销则不取消。
  ///
  /// 使用 `Future.microtask` 而非 `Timer(Duration.zero)`：
  /// microtask 在当前事件循环末尾执行，确保 autoDispose 的 cancel
  /// 在 scopedBuild 排程的后台 microtask（如 _syncFromServer）之前执行。
  /// Timer(Duration.zero) 推迟到下一个事件循环，会导致后台任务在
  /// cancel 之前执行到 mock DAO 报错。
  ///
  /// 竞态说明：Riverpod 3.x 的 rebuild 时序为同步（onDispose -> build
  /// 在同一方法中），microtask 在两者之后执行，revoke 一定先于 microtask。
  /// 若 Riverpod 未来引入异步 rebuild（onDispose 和 build 之间有 await），
  /// 需重新评估。
  void schedule() {
    Future.microtask(() {
      if (!_revoked) _token.cancel();
    });
  }

  /// 撤销已排程的取消（rebuild 时调用，保留在途 token）。
  void revoke() => _revoked = true;
}

mixin CancelScope<T> on Notifier<T> {
  CancelToken? _cancelToken;
  _DeferredCancel? _pendingCancel;

  /// 当前生命周期的 CancelToken。
  ///
  /// 取消由本 mixin 在 dispose 时自动触发（延迟一个 microtask，以兼容
  /// Riverpod 3.x 的 rebuild→onDispose 语义，避免误取消在途请求），一般无需
  /// 外部调用 `cancel()`。如有特殊取消需求（如用户点击取消按钮），可直接调用。
  static final _dummyToken = CancelToken();
  CancelToken get cancelToken => _cancelToken ?? _dummyToken;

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
    final token = cancelToken;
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
    final token = cancelToken;
    try {
      return await block(token);
    } on CancelledException {
      return null;
    }
  }

  /// mixin 接管 build()，自动完成 token 创建和 dispose 注册。
  ///
  /// 每次 build 创建新 token；取消仅发生在**真正 dispose** 时，rebuild 不会
  /// 取消在途 token（见文件头「取消时机」说明）。
  ///
  /// 机制：上一代理的 onDispose 会排程一个延迟取消，本 build() 先撤销它
  /// （rebuild 场景，保留在途 token）；本 build 自己的 onDispose 也排程延迟
  /// 取消，仅当没有后续 build（final dispose）时才会真正执行。
  @override
  T build() {
    // 若本次是 rebuild：撤销上一代理在 onDispose 中排程的延迟取消，
    // 使上一代际的在途请求 token 得以保留。
    _pendingCancel?.revoke();
    final token = CancelToken();
    _cancelToken = token;
    final pending = _DeferredCancel(token);
    _pendingCancel = pending;
    ref.onDispose(() {
      // rebuild 与 final dispose 都会进入此处。延迟到 microtask，若紧接着
      // 本代理再次 build() 会撤销它（rebuild），否则执行取消（final dispose）。
      pending.schedule();
    });
    return scopedBuild();
  }

  /// 子类实现，替代原 [Notifier.build]。
  T scopedBuild();
}
