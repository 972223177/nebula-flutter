import 'dart:async';

import 'package:flutter/material.dart';


import '../theme/app_spacing.dart';

/// 通知横幅类型。
enum BannerType { error, success, info }

/// 顶部通知横幅 Widget — 带滑入动画的 Overlay 通知。
///
/// 从 [TopNotification] 拆分出的纯 UI 组件，支持 error/success/info 三种类型，
/// 按 Material 3 colorScheme 自动着色。
class TopBanner extends StatefulWidget {
  final String message;
  final BannerType type;
  final IconData icon;
  final VoidCallback onDismiss;
  final Duration duration;

  const TopBanner({
    super.key,
    required this.message,
    required this.type,
    required this.icon,
    required this.onDismiss,
    required this.duration,
  });

  @override
  State<TopBanner> createState() => _TopBannerState();
}

class _TopBannerState extends State<TopBanner>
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
      BannerType.error => scheme.errorContainer,
      BannerType.success => scheme.primaryContainer,
      BannerType.info => scheme.secondaryContainer,
    };
  }

  Color _fgFor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (widget.type) {
      BannerType.error => scheme.onErrorContainer,
      BannerType.success => scheme.onPrimaryContainer,
      BannerType.info => scheme.onSecondaryContainer,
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
          elevation: 3,
          borderRadius: BorderRadius.circular(28),
          color: bg,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.md,
            ),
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
                  icon: const Icon(Icons.close, size: 18),
                  color: fg,
                  onPressed: widget.onDismiss,
                  tooltip: '关闭',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(AppSpacing.fabMiniSize, AppSpacing.fabMiniSize),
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
