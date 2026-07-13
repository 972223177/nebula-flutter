import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 欢迎页：角色 emoji + 标题 + 推荐问题 chip。
class WelcomeView extends StatelessWidget {
  final String emoji;
  final String title;
  final String subtitle;
  final List<String> questions;
  final void Function(String question) onQuestionTap;

  const WelcomeView({
    super.key,
    required this.emoji,
    required this.title,
    required this.subtitle,
    required this.questions,
    required this.onQuestionTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _FloatingEmoji(emoji: emoji),
            AppSpacing.gapLg,
            Text(title, style: theme.textTheme.titleLarge),
            AppSpacing.gapXs,
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            AppSpacing.gapXxl,
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.center,
              children: questions
                  .map((q) => ActionChip(
                        label: Text('💬 $q'),
                        backgroundColor: scheme.secondaryContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                        ),
                        labelStyle: theme.textTheme.bodyMedium,
                        onPressed: () => onQuestionTap(q),
                      ))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 带浮动动画的 emoji 容器。
class _FloatingEmoji extends StatefulWidget {
  final String emoji;
  const _FloatingEmoji({required this.emoji});

  @override
  State<_FloatingEmoji> createState() => _FloatingEmojiState();
}

class _FloatingEmojiState extends State<_FloatingEmoji>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 与可见性联动：仅在 TickerMode 启用（页面可见）时驱动无限浮动动画；
    // 页面被其它路由遮盖 / 所在层不可见时 TickerMode 关闭，停止 controller，
    // 避免其持续 repeat 空转浪费资源（M7）。
    // didChangeDependencies 会在 TickerMode 变化时被重新调用，从而自动恢复/暂停。
    if (TickerMode.valuesOf(context).enabled) {
      if (!_anim.isAnimating) _anim.repeat(reverse: true);
    } else {
      _anim.stop();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, -4 * _anim.value),
        child: child,
      ),
      child: Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(widget.emoji, style: const TextStyle(fontSize: 36)),
        ),
      ),
    );
  }
}
