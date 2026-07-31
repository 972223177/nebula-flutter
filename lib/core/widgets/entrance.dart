import 'dart:async';

import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_motion.dart';

/// 入场微交互容器 — fadeIn + 可选 scale / slideY。
///
/// 基于 [AnimationController]（Ticker 驱动），与 `flutter_test` 的
/// `pumpAndSettle` 兼容；不使用 `flutter_animate` 的隐式 Timer 形式
/// （其在测试下会残留 pending Timer 触发 `!timersPending` 断言失败）。
///
/// [delay] 为 0 时直接 `forward`（无 Timer）；非零时由 [Timer] 触发，
/// 并在 `dispose` 时取消，不会残留 pending Timer（规避 flutter_test
/// 的 `!timersPending` 断言）。列表 stagger / 锚点延迟入场请传 [delay]
/// 并配合 `key` 使用，避免重建时重放动画。
///
/// 配合列表使用时，为 [child] 的包裹层传入稳定的 `key`
/// （如 `ValueKey(item.id)`），使 Flutter 在列表重建/滚动时复用同一
/// [Entrance] 元素、保留已完成的动画状态，仅新条目首次出现时播放一次。
class Entrance extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;

  /// 起始缩放（≠1 时附加 [ScaleTransition]）。自己发出的气泡用 0.8 表现弹出。
  final double scaleBegin;

  /// 起始位移（非 null 时附加 [SlideTransition]）。收到消息从底部滑入用
  /// `Offset(0, 1)`。
  final Offset? slideBegin;

  const Entrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = AppMotion.medium,
    this.scaleBegin = 1,
    this.slideBegin,
  });

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
    _fade = CurvedAnimation(parent: _ctrl, curve: AppMotion.standard);
    _scale = Tween<double>(begin: widget.scaleBegin, end: 1).animate(
      CurvedAnimation(parent: _ctrl, curve: AppMotion.standard),
    );
    _slide = Tween<Offset>(
      begin: widget.slideBegin ?? Offset.zero,
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: AppMotion.decelerate));
    if (widget.delay == Duration.zero) {
      // 零延迟直接播放，避免创建 Timer（否则测试 dispose 后仍 pending，
      // 触发 flutter_test 的 !timersPending 断言）。
      _ctrl.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = FadeTransition(opacity: _fade, child: widget.child);
    if (widget.scaleBegin != 1) {
      child = ScaleTransition(scale: _scale, child: child);
    }
    if (widget.slideBegin != null) {
      child = SlideTransition(position: _slide, child: child);
    }
    return child;
  }
}
