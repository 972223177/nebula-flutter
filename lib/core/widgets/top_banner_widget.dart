import 'dart:async';

import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 通知横幅类型。
enum BannerType { error, success, info }

/// 顶部通知横幅 Widget — 带 spring 滑入/滑出动画的 Overlay 通知。
///
/// 从 [TopNotification] 拆分出的纯 UI 组件，支持 error/success/info 三种类型，
/// 按 Material 3 colorScheme 自动着色，暗色下以极光强调色光晕替代硬投影。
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

  /// 向上拖拽超过此距离(px)即视为关闭手势,与速度阈值互补,
  /// 避免合成手势下 velocity 估算失真导致不关闭。
  static const double _dismissDragThreshold = 45;

  /// 当前拖拽累计位移(向上为负),用于距离阈值判定。
  double _dragOffsetY = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 420),
      vsync: this,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));
    // 入场动画完成后再排自动消失 Timer:入场期间 _controller 仍在 forward,
    // 若此时 Timer 触发,_dismiss() 的 isAnimating 守卫会直接 no-op,
    // 而 Timer 只触发一次且不重排,会导致 onDismiss 永久丢失。
    _controller.forward().then((_) {
      if (mounted) _startDismissTimer();
    });
  }

  void _startDismissTimer() {
    _dismissTimer = Timer(widget.duration, _autoDismiss);
  }

  void _autoDismiss() {
    _dismissTimer = null;
    _dismiss();
  }

  void _dismiss() {
    if (!_controller.isAnimating) {
      _controller.reverse().then((_) {
        if (mounted) widget.onDismiss();
      });
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _controller.dispose();
    super.dispose();
  }

  Color _bgFor(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    return switch (widget.type) {
      BannerType.error => scheme.errorContainer,
      BannerType.success => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.16)
          : scheme.primaryContainer,
      BannerType.info => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.12)
          : scheme.secondaryContainer,
    };
  }

  Color _fgFor(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    return switch (widget.type) {
      BannerType.error => scheme.onErrorContainer,
      BannerType.success => isDark && auroraColors != null
          ? auroraColors.onDeep
          : scheme.onPrimaryContainer,
      BannerType.info => isDark && auroraColors != null
          ? auroraColors.onDeep
          : scheme.onSecondaryContainer,
    };
  }

  /// 类型对应的极光强调色，用于图标背景与暗色光晕。
  /// 暗色下成功/提示走 auroraColors.aurora（加载过渡类同源），破坏性保留 scheme.error。
  Color _accentFor(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    return switch (widget.type) {
      BannerType.error => scheme.error,
      BannerType.success => isDark && auroraColors != null
          ? auroraColors.aurora
          : scheme.primary,
      BannerType.info => isDark && auroraColors != null
          ? auroraColors.aurora
          : scheme.tertiary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final theme = Theme.of(context);
    final bg = _bgFor(context);
    final fg = _fgFor(context);
    final accent = _accentFor(context);
    final isDark = theme.brightness == Brightness.dark;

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
        onVerticalDragStart: (_) => _dragOffsetY = 0,
        onVerticalDragUpdate: (details) {
          if (details.primaryDelta != null) {
            _dragOffsetY += details.primaryDelta!;
          }
        },
        onVerticalDragEnd: (details) {
          // 快甩(高负速度)或拖拽超过距离阈值,均视为关闭手势。
          final flickUp = details.primaryVelocity != null &&
              details.primaryVelocity! < -200;
          final draggedUp = _dragOffsetY <= -_dismissDragThreshold;
          if (flickUp || draggedUp) {
            _dismissTimer?.cancel();
            _dismissTimer = null;
            _dismiss();
          }
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
            boxShadow: isDark
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35),
                      blurRadius: 24,
                      spreadRadius: -6,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Material(
            elevation: isDark ? 0 : 3,
            borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
            color: bg,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: AppSpacing.md,
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: NebulaIcon.semantic(widget.icon, AppIconSemanticSize.small, color: accent),
                  ),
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
                    icon: const NebulaIcon(Icons.close, size: 18),
                    color: fg,
                    onPressed: _dismiss,
                    tooltip: '关闭',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(
                        AppSpacing.fabMiniSize,
                        AppSpacing.fabMiniSize,
                      ),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
