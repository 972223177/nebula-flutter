import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';

/// 打字指示器：三点依次亮起动画。
class TypingIndicator extends StatefulWidget {
  const TypingIndicator({super.key});

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dot(color, _opacityAt(0)),
            AppSpacing.gapXs,
            _dot(color, _opacityAt(1)),
            AppSpacing.gapXs,
            _dot(color, _opacityAt(2)),
          ],
        );
      },
    );
  }

  double _opacityAt(int pos) {
    final p = (_anim.value - pos * 0.33).clamp(0.0, 0.33) / 0.33;
    return 0.3 + p * 0.7;
  }

  Widget _dot(Color color, double opacity) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: color.withValues(alpha: opacity),
        shape: BoxShape.circle,
      ),
    );
  }
}
