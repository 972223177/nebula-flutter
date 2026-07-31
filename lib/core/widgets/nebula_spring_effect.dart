import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'package:nebula_flutter/core/theme/app_motion.dart';

/// 物理弹簧按压回弹容器（D-15-01）。
///
/// **设计意图**：
/// - 用 [SpringSimulation] + [AnimationController] 驱动 child 的按压缩放
///   （0.95 ↔ 1.0），替代 `AnimatedScale` 的曲线动画，产生自然的物理回弹；
/// - 尊重 `MediaQuery.disableAnimationsOf(context)`（A11Y-02），
///   当 reduced-motion 开启时跳过弹簧动画，child 渲染不变但 `onTap` 仍触发；
/// - 本组件仅提供弹簧交互能力，**不**附加任何语义标签（由上层 CTA 组件负责）。
///
/// **dumb 约束（D-13-03）**：不耦合 GoRouter / Riverpod，仅依赖 Theme 令牌。
class NebulaSpringEffect extends StatefulWidget {
  /// 被弹簧包裹的子 widget。
  final Widget child;

  /// 点击回调（弹簧动画不阻塞回调）。
  final VoidCallback onTap;

  const NebulaSpringEffect({
    super.key,
    required this.child,
    required this.onTap,
  });

  @override
  State<NebulaSpringEffect> createState() => _NebulaSpringEffectState();
}

class _NebulaSpringEffectState extends State<NebulaSpringEffect>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const double _pressedScale = 0.95;
  static const double _idleScale = 1.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: _idleScale,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _controller.animateWith(SpringSimulation(
      AppMotion.defaultSpring,
      _controller.value, // start from current position (handles interrupted)
      target,
      0, // velocity
    ));
  }

  @override
  Widget build(BuildContext context) {
    // A11Y-02: reduced-motion → skip animation, render child directly
    if (MediaQuery.disableAnimationsOf(context)) {
      return GestureDetector(
        onTapUp: (_) => widget.onTap(),
        behavior: HitTestBehavior.translucent,
        child: widget.child,
      );
    }

    return GestureDetector(
      onTapDown: (_) => _animateTo(_pressedScale),
      onTapUp: (_) {
        _animateTo(_idleScale);
        widget.onTap();
      },
      onTapCancel: () => _animateTo(_idleScale),
      behavior: HitTestBehavior.translucent,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: _controller.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
