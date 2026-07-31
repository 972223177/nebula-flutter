import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';

/// 取消作用域 mixin，供 [Notifier] 使用。
///
/// 自动接管 `build()`：创建新生命周期 token -> 注册 dispose。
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
/// cancelToken **仅在 final dispose 时取消**，rebuild（依赖变化触发的重建）时
/// **不会**取消旧 token--这正是本 mixin 与朴素实现的关键差异。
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
/// 在 rebuild 的 tear-down 阶段，`_cancelToken` 仍是旧 token -> 旧在途请求被
/// 取消 -> 表现为「加载中瞬间被取消、不报错」（`code=1012 请求已取消`）。
/// 群信息页 `loadGroup` 同步置 `GroupLoading` 即触发此路径。
///
/// ### 本 mixin 的做法
///
/// 用一个 `_isDisposing` 布尔 + microtask 延迟区分 rebuild 和 final dispose：
///
/// - `onDispose` 时设 `_isDisposing = true` + 排程 microtask 检查
/// - 若紧接着 `build()`（rebuild），build 重置 `_isDisposing = false` ->
///   microtask 检查时为 false -> 不取消，旧在途 token 保留
/// - 若无后续 build（final dispose），microtask 检查时为 true -> 取消
///
/// 这与 .NET CancellationToken、Dio CancelToken 等行业标准一致--取消只关联
/// 生命周期（widget/notifier 销毁），不因 rebuild 中断在途请求。
///
/// rebuild 后旧请求正常完成，数据由新请求自然覆盖（或从 SSOT 层读取最新值）。
/// 旧 token 对应的 completer 在 PendingPool 中等待响应正常到达后 complete，
/// 不会永久挂起。
///
/// ### 为什么用 `Future.microtask` 而非 `Timer(Duration.zero)`？
///
/// microtask 在当前事件循环末尾执行，确保 autoDispose 的 cancel 在
/// scopedBuild 排程的后台 microtask（如 _syncFromServer）之前执行。
/// Timer(Duration.zero) 推迟到下一个事件循环，会导致后台任务在
/// cancel 之前执行到 mock DAO 报错（autoDispose 测试已验证）。
///
/// 竞态说明：Riverpod 3.x 的 rebuild 时序为同步（onDispose -> build
/// 在同一方法中），microtask 在两者之后执行，build 的重置一定先于 microtask。
/// 若 Riverpod 未来引入异步 rebuild（onDispose 和 build 之间有 await），
/// 需重新评估。
///
/// ## withCancel - 自动处理取消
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

  /// 标记是否正在 dispose（区分 rebuild vs final dispose）。
  ///
  /// - onDispose 设为 true
  /// - build 重置为 false（rebuild 时撤销取消）
  /// - microtask 检查：true -> final dispose -> cancel；false -> rebuild -> 保留
  bool _isDisposing = false;

  /// 当前生命周期的 CancelToken。
  ///
  /// 若在 build() 之前访问（不应发生但防御），返回永不被取消的 dummy token。
  static final _dummyToken = CancelToken();
  CancelToken get cancelToken => _cancelToken ?? _dummyToken;

  /// 同步 dispose 守卫：onDispose 中同步置 true，build 中同步重置 false。
  ///
  /// 比 [cancelToken.isCancelled] 更早感知 dispose（后者需等 microtask 延迟置位）。
  /// 用于在 stream listener / microtask / 非 gRPC 异步操作（Drift/SP）中
  /// 拦截 dispose 后的状态变更。
  ///
  /// 替代各 Notifier 自定义的 `_disposed` 布尔守卫。
  @protected
  bool get isDisposing => _isDisposing;

  /// 在当前生命周期内执行 [block]，[CancelledException] 在 scope 边界自动捕获。
  ///
  /// [block] 的参数 [token] 与 [cancelToken] 相同，绑定的是同一个生命周期，
  /// 无需手动捕获。取消时静默返回，不向上抛异常。
  ///
  /// 等价于 Kotlin 的 `coroutineScope { ... }`--scope 内 throw 的取消异常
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
  /// 每次 build 创建新 token + 重置 `_isDisposing`（撤销上一代际的延迟取消）。
  /// onDispose 设 `_isDisposing = true` + 排程 microtask：
  /// - rebuild：build 已重置 `_isDisposing` -> microtask 不取消
  /// - final dispose：无后续 build -> microtask 取消
  @override
  T build() {
    // rebuild 时撤销上一代理在 onDispose 中排程的取消，保留在途 token。
    // final dispose 时此处不会被调用，_isDisposing 保持 true。
    _isDisposing = false;
    _cancelToken = CancelToken();
    ref.onDispose(() {
      _isDisposing = true;
      Future.microtask(() {
        if (_isDisposing) {
          _cancelToken?.cancel();
        }
      });
    });
    return scopedBuild();
  }

  /// 子类实现，替代原 [Notifier.build]。
  T scopedBuild();
}
