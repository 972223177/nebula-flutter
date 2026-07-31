import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/widgets/top_banner_widget.dart';

/// 全局 NavigatorKey，挂载在 MaterialApp.router 上，提供应用级 Overlay。
///
/// TopNotification 默认使用此 key 的 overlay 插入通知，使其不随页面销毁而消失。
///
/// 豁免说明：本 key 为 `GlobalKey<NavigatorState>`，用作 `MaterialApp.router` 的
/// `navigatorKey`——这是 Flutter 官方提供的「在任意位置访问应用级导航/Overlay」的
/// 标准机制，与 CODEBUDDY 禁用清单中「`GlobalKey<State>` 跨层访问 State 修改页面状态」
/// 的禁止项不同（后者指用 key 跨层直接读写某个 Widget 的 State 造成副作用与性能开销）。
/// 此处仅读取 `currentState?.overlay` 以插入全局通知浮层，不触碰任何页面 State，
/// 故作为必要的全局 Overlay 通道获准使用。
final globalNavigatorKeyProvider =
    Provider<GlobalKey<NavigatorState>>((ref) => GlobalKey<NavigatorState>());

/// 顶部通知横幅 — 全局 Overlay 实现。
///
/// 在应用顶层 Overlay 中显示浮层通知，自动消失，支持滑动关闭。
/// 页面切换、路由跳转、页面销毁均不影响已弹出的通知。
///
/// ## 无 BuildContext 调用（推荐，全局级别）：
/// ```dart
/// TopNotification.showError('注册失败，请重试');
/// TopNotification.showSuccess('登录成功');
/// ```
/// 需在应用启动时调用 [TopNotification.init] 注入 container。
///
/// ## 有 BuildContext 调用（向后兼容，页面级别）：
/// ```dart
/// TopNotification.showErrorCtx(context, '注册失败');
/// ```
/// 使用当前页的 Overlay，页面销毁时通知会消失。
class TopNotification {
  TopNotification._();

  static const _log = NebulaLogger('TopNotification');

  /// 持有 [ProviderContainer] 以便无需 BuildContext 访问全局 navigatorKey。
  static ProviderContainer? _container;

  /// 类型配置：统一 error/success/info 的图标与默认持续时间。
  static const _typeConfigs = {
    BannerType.error: _TypeConfig(Icons.error_outline, Duration(seconds: 3)),
    BannerType.success:
        _TypeConfig(Icons.check_circle_outline, Duration(seconds: 2)),
    BannerType.info: _TypeConfig(Icons.info_outline, Duration(seconds: 3)),
  };

  /// 初始化全局容器引用。应在 App 启动时调用一次。
  static void init(ProviderContainer container) {
    _container = container;
  }

  /// 获取全局 Overlay（通过 navigatorKey），若不可用则返回 null。
  static OverlayState? get _globalOverlay {
    if (_container == null) return null;
    try {
      final key = _container!.read(globalNavigatorKeyProvider);
      return key.currentState?.overlay;
    } catch (e) {
      _log.debug('获取全局 Overlay 失败: $e');
      return null;
    }
  }

  // ── 全局调用（无 BuildContext） ──

  static void showError(String message, {Duration? duration}) =>
      _showGlobal(
        message: message,
        type: BannerType.error,
        duration: duration,
      );

  static void showSuccess(String message, {Duration? duration}) =>
      _showGlobal(
        message: message,
        type: BannerType.success,
        duration: duration,
      );

  static void showInfo(String message, {Duration? duration}) =>
      _showGlobal(
        message: message,
        type: BannerType.info,
        duration: duration,
      );

  // ── 向后兼容调用（使用本地 BuildContext） ──

  static void showErrorCtx(BuildContext context, String message,
          {Duration? duration}) =>
      _show(
        context,
        message: message,
        type: BannerType.error,
        duration: duration,
      );

  static void showSuccessCtx(BuildContext context, String message,
          {Duration? duration}) =>
      _show(
        context,
        message: message,
        type: BannerType.success,
        duration: duration,
      );

  static void showInfoCtx(BuildContext context, String message,
          {Duration? duration}) =>
      _show(
        context,
        message: message,
        type: BannerType.info,
        duration: duration,
      );

  // ── 内部统一入口 ──

  static void _showGlobal({
    required String message,
    required BannerType type,
    Duration? duration,
  }) {
    final overlay = _globalOverlay;
    if (overlay == null) return;
    _insertBanner(
      overlay,
      message: message,
      type: type,
      duration: duration,
    );
  }

  static void _show(
    BuildContext context, {
    required String message,
    required BannerType type,
    Duration? duration,
  }) {
    final overlay = Overlay.of(context);
    _insertBanner(
      overlay,
      message: message,
      type: type,
      duration: duration,
    );
  }

  static void _insertBanner(
    OverlayState overlay, {
    required String message,
    required BannerType type,
    Duration? duration,
  }) {
    final config = _typeConfigs[type]!;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => TopBanner(
        message: message,
        type: type,
        icon: config.icon,
        duration: duration ?? config.duration,
        onDismiss: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }
}

/// 类型配置：捆绑 icon + 默认持续时间。
class _TypeConfig {
  final IconData icon;
  final Duration duration;
  const _TypeConfig(this.icon, this.duration);
}
