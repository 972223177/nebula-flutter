import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 二次返回退出守卫。
///
/// 在根路由（Home/Login）下，首次系统返回仅提示「再按一次退出应用」，
/// 窗口期内（[timeout]）再次返回才允许真正退出。用于 Android 端「双击返回退出」。
///
/// 纯逻辑、无 Flutter 依赖，便于单元测试。[clock] 可注入以控制时间。
class ExitDoubleBackGuard {
  /// 两次返回的最大允许间隔，超出则视为重新计时。
  static const Duration timeout = Duration(seconds: 2);

  final DateTime Function() _clock;
  DateTime? _lastBackPress;

  /// [clock] 默认取 [DateTime.now]，测试时可注入自定义时钟。
  ExitDoubleBackGuard({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// 是否应执行退出。
  ///
  /// - 首次调用或距上次超过 [timeout]：返回 `false`，并刷新计时起点；
  /// - 窗口期内再次调用：返回 `true`，并清空计时（下次重新计时）。
  bool shouldExit() {
    final now = _clock();
    if (_lastBackPress == null || now.difference(_lastBackPress!) > timeout) {
      _lastBackPress = now;
      return false;
    }
    _lastBackPress = null;
    return true;
  }

  /// 清空计时状态（如离开根路由时调用，避免旧计时跨页面残留）。
  void reset() => _lastBackPress = null;
}

/// 跨 [LoadingBarrierBackDispatcher] 与 HomePage [PopScope] 共享的二次返回守卫实例。
///
/// 二者都需拦截根路由系统返回并复用同一计时窗口：若各自持有独立实例，
/// 两次返回会落到不同计时器上导致「双击退出」判断失效。以 provider 承载，
/// 在单个 [ProviderContainer] 内为单例，跨测试（各自独立 container）天然隔离。
final exitDoubleBackGuardProvider =
    Provider<ExitDoubleBackGuard>((ref) => ExitDoubleBackGuard());
