import 'package:flutter/material.dart';

/// 顶部通知横幅。
///
/// 在页面顶部显示浮层通知，自动消失，支持滑动关闭或点击关闭按钮。
/// 无第三方依赖，纯 Overlay 实现。
///
/// 用法：
/// ```dart
/// TopNotification.showError(context, '注册失败，请重试');
/// TopNotification.showSuccess(context, '登录成功');
/// ```
///
/// 注意：调用方需持有有效的 [BuildContext]（通常在 Widget 的 build 中即可获取）。
class TopNotification {
  TopNotification._();

  static const Color _errorColor = Color(0xFFE53935);
  static const Color _successColor = Color(0xFF43A047);
  static const Color _infoColor = Color(0xFF1E88E5);

  /// 显示错误通知（红色背景，3s）。
  static void showError(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      backgroundColor: _errorColor,
      icon: Icons.error_outline,
      duration: duration,
    );
  }

  /// 显示成功通知（绿色背景，2s）。
  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      backgroundColor: _successColor,
      icon: Icons.check_circle_outline,
      duration: duration,
    );
  }

  /// 显示信息通知（蓝色背景，3s）。
  static void showInfo(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      backgroundColor: _infoColor,
      icon: Icons.info_outline,
      duration: duration,
    );
  }

  // -- 内部实现 --

  static void _show(
    BuildContext context, {
    required String message,
    required Color backgroundColor,
    required IconData icon,
    Duration duration = const Duration(seconds: 3),
  }) {
    final overlay = Overlay.of(context);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopBanner(
        message: message,
        backgroundColor: backgroundColor,
        icon: icon,
        onDismiss: () => entry.remove(),
      ),
    );

    overlay.insert(entry);
    Future.delayed(duration, () {
      if (entry.mounted) entry.remove();
    });
  }
}

// ==========================================================================
// 内部组件
// ==========================================================================

class _TopBanner extends StatefulWidget {
  final String message;
  final Color backgroundColor;
  final IconData icon;
  final VoidCallback onDismiss;

  const _TopBanner({
    required this.message,
    required this.backgroundColor,
    required this.icon,
    required this.onDismiss,
  });

  @override
  State<_TopBanner> createState() => _TopBannerState();
}

class _TopBannerState extends State<_TopBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;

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
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;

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
            widget.onDismiss();
          }
        },
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          color: widget.backgroundColor,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(widget.icon, color: Colors.white, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.message,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: widget.onDismiss,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close, color: Colors.white70, size: 18),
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
