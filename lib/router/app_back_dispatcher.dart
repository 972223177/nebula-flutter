import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/exit_double_back_guard.dart';
import '../core/widgets/operation_loading.dart';
import '../core/widgets/top_notification.dart';

/// 系统返回键处理器（根 [RootBackButtonDispatcher]）。
///
/// 是 Android 系统返回键的切入点。本类只在「根路由」这一层做两件事：
/// 1. loading 遮罩激活 → 关闭遮罩并消费返回（不退出）；
/// 2. 真正在根路由（无任何可 pop 内容）→ 首次提示「再按一次退出」，窗口期内
///    再次返回才真正退出（[SystemNavigator.pop]）。
///
/// 其余所有返回（抽屉关闭 / 子页出栈 / 弹窗关闭）一律交由框架处理：
/// [MaterialApp.router] 已通过 [BackButtonDispatcher.addCallback] 注册了自身
/// 的路由 pop 回调（驱动 [RouterDelegate.popRoute]），[invokeCallback] 通过
/// [super.invokeCallback] 触发它，由 GoRouter 沿当前 Navigator 链
/// [Navigator.maybePop] 自动关闭抽屉（[LocalHistoryEntry]）/ 子页（嵌套
/// Navigator）/ 弹窗（[ModalRoute]），预测返回预览也由引擎基于各 Route 的
/// popDisposition 驱动，无需本类干预。
///
/// **为何覆盖 [invokeCallback] 而非 [addCallback]**：[MaterialApp.router] 在拿到
/// [backButtonDispatcher] 后会通过 [addCallback] 注册自身的路由 pop 回调
/// （驱动 [RouterDelegate.popRoute]）。若再自行 [addCallback] 一次，同一
/// dispatcher 上将挂 2 个回调，[invokeCallback] 内部 `_callbacks.single`
/// 会抛 `StateError: Too many elements`（2026-07 生产崩溃）。覆盖
/// [invokeCallback] 即可在不增加回调数量的前提下，于框架回调之前插入自定义逻辑。
class LoadingBarrierBackDispatcher extends RootBackButtonDispatcher {
  /// 全局 Riverpod 容器（生产环境是顶层 [ProviderContainer]，测试环境
  /// 由 `ProviderContainer(overrides: ...)` 提供）。
  final ProviderContainer container;

  final ExitDoubleBackGuard _exitGuard = ExitDoubleBackGuard();

  LoadingBarrierBackDispatcher({required this.container});

  /// 覆盖 [BackButtonDispatcher.invokeCallback]，注入「遮罩关闭 / 根路由双击退出」
  /// 逻辑，未消费时回退到框架自身的路由 pop 回调。
  ///
  /// 返回 true 表示本次返回已被消费；返回 false 则交由 [super.invokeCallback]
  /// （即 [MaterialApp.router] 注册的回调）走标准 [Navigator.maybePop]。
  @override
  Future<bool> invokeCallback(Future<bool> defaultValue) async {
    // 1. loading 遮罩激活 → 关闭遮罩并消费返回（不退出）。
    final op = container.read(operationNotifierProvider);
    if (op.isActive) {
      container.read(operationNotifierProvider.notifier).stop();
      return true;
    }

    // 2. 交给框架处理抽屉 / 子页 / 弹窗（成功 pop 返回 true，无任何可 pop
    //    内容时返回 false）。预测返回预览由引擎驱动，本类不介入。
    final popped = await super.invokeCallback(defaultValue);
    if (popped) return true;

    // 3. 真正在根路由（无抽屉 / 子页 / 弹窗可关闭）→ 二次返回才退出。
    if (_exitGuard.shouldExit()) {
      await SystemNavigator.pop();
      return true;
    }
    TopNotification.showInfo('再按一次退出应用');
    return true;
  }
}
