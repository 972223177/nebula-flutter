import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/nebula_logger.dart';

/// 全局 NavigatorKey，挂载在 MaterialApp.router 上，提供应用级 Overlay。
///
/// TopNotification 默认使用此 key 的 overlay 插入通知，使其不随页面销毁而消失。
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

  static final _log = NebulaLogger('TopNotification');

  /// 持有 [ProviderContainer] 以便无需 BuildContext 访问全局 navigatorKey。
  static ProviderContainer? _container;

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

  static void showError(
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _showGlobal(
      message: message,
      type: _BannerType.error,
      icon: Icons.error_outline,
      duration: duration,
    );
  }

  static void showSuccess(
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _showGlobal(
      message: message,
      type: _BannerType.success,
      icon: Icons.check_circle_outline,
      duration: duration,
    );
  }

  static void showInfo(
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _showGlobal(
      message: message,
      type: _BannerType.info,
      icon: Icons.info_outline,
      duration: duration,
    );
  }

  // ── 向后兼容调用（使用本地 BuildContext） ──

  static void showErrorCtx(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      type: _BannerType.error,
      icon: Icons.error_outline,
      duration: duration,
    );
  }

  static void showSuccessCtx(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      type: _BannerType.success,
      icon: Icons.check_circle_outline,
      duration: duration,
    );
  }

  static void showInfoCtx(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      type: _BannerType.info,
      icon: Icons.info_outline,
      duration: duration,
    );
  }

  // ── 内部实现 ──

  /// 全局 Overlay 通知。
  static void _showGlobal({
    required String message,
    required _BannerType type,
    required IconData icon,
    Duration duration = const Duration(seconds: 3),
  }) {
    final overlay = _globalOverlay;
    if (overlay == null) return; // 全局 Overlay 未就绪，静默丢弃
    _insertBanner(overlay, message: message, type: type, icon: icon, duration: duration);
  }

  /// 本地 Overlay 通知（页面级）。
  static void _show(
    BuildContext context, {
    required String message,
    required _BannerType type,
    required IconData icon,
    Duration duration = const Duration(seconds: 3),
  }) {
    final overlay = Overlay.of(context);
    _insertBanner(overlay, message: message, type: type, icon: icon, duration: duration);
  }

  static void _insertBanner(
    OverlayState overlay, {
    required String message,
    required _BannerType type,
    required IconData icon,
    Duration duration = const Duration(seconds: 3),
  }) {
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopBanner(
        message: message,
        type: type,
        icon: icon,
        duration: duration,
        onDismiss: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }
}

enum _BannerType { error, success, info }

// ==========================================================================
// 内部组件（不变）
// ==========================================================================

class _TopBanner extends StatefulWidget {
  final String message;
  final _BannerType type;
  final IconData icon;
  final VoidCallback onDismiss;
  final Duration duration;

  const _TopBanner({
    required this.message,
    required this.type,
    required this.icon,
    required this.onDismiss,
    required this.duration,
  });

  @override
  State<_TopBanner> createState() => _TopBannerState();
}

class _TopBannerState extends State<_TopBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();

    _dismissTimer = Timer(widget.duration, _autoDismiss);
  }

  void _autoDismiss() {
    _dismissTimer = null;
    widget.onDismiss();
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _controller.dispose();
    super.dispose();
  }

  /// M3: 按类型映射语义色 (colorScheme)。
  Color _bgFor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (widget.type) {
      _BannerType.error => scheme.errorContainer,
      _BannerType.success => scheme.primaryContainer,
      _BannerType.info => scheme.secondaryContainer,
    };
  }

  Color _fgFor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (widget.type) {
      _BannerType.error => scheme.onErrorContainer,
      _BannerType.success => scheme.onPrimaryContainer,
      _BannerType.info => scheme.onSecondaryContainer,
    };
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final theme = Theme.of(context);
    final bg = _bgFor(context);
    final fg = _fgFor(context);

    return AnimatedBuilder(
      animation: _slide,
      builder: (_, child) {
        return Positioned(
          top: top,
          left: 8,
          right: 8,
          child: SlideTransition(position: _slide, child: child),
        );
      },
      child: GestureDetector(
        onVerticalDragEnd: (details) {
          if (details.primaryVelocity != null &&
              details.primaryVelocity! < -200) {
            _dismissTimer?.cancel();
            _dismissTimer = null;
            widget.onDismiss();
          }
        },
        child: Material(
          // M3: elevation 改为 3 (M3 通知建议 1~3dp,大投影显得突兀)
          elevation: 3,
          // M3: 28dp 圆角 (shape.corner.extraLarge),与 Dialog/SnackBar 一致
          borderRadius: BorderRadius.circular(28),
          color: bg,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Icon(widget.icon, color: fg, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: fg,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  // M3: 关闭按钮使用 IconButton.styleFrom
                  icon: const Icon(Icons.close, size: 18),
                  color: fg,
                  onPressed: widget.onDismiss,
                  tooltip: '关闭',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(32, 32),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
