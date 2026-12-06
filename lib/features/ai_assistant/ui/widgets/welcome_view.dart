import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/router/route_observer.dart';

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
    // 21-ai-aurora-home：暗色下取 auroraColors 用于文字/极光取色。
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _FloatingEmoji(emoji: emoji),
            AppSpacing.gapLg,
            // 暗色下用 onDeep 前景色，与 seedDeep 主场协调。
            Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                color: isDark ? auroraColors?.onDeep : null,
              ),
            ),
            AppSpacing.gapXs,
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isDark
                    ? auroraColors?.onDeepMuted
                    : scheme.onSurfaceVariant,
              ),
            ),
            AppSpacing.gapXxl,
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.center,
              children: List.generate(questions.length, (i) {
                final q = questions[i];
                return ActionChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 21-ai-aurora-home：等宽数字角标 01/02/03 极简科技排版。
                      Text(
                        (i + 1).toString().padLeft(2, '0'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isDark
                              ? auroraColors?.aurora.withValues(alpha: 0.6)
                              : scheme.primary,
                          letterSpacing: 1.2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      AppSpacing.gapXs,
                      Text('💬 $q'),
                    ],
                  ),
                  backgroundColor: isDark
                      ? auroraColors?.onDeep.withValues(alpha: 0.06)
                      : scheme.secondaryContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                    side: BorderSide(
                      color: isDark
                          ? (auroraColors?.onDeep.withValues(alpha: 0.16) ??
                              scheme.outlineVariant)
                          : scheme.outlineVariant.withValues(alpha: 0.3),
                      width: 0.5,
                    ),
                  ),
                  labelStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: isDark ? auroraColors?.onDeep : null,
                  ),
                  onPressed: () => onQuestionTap(q),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// 带浮动动画的 emoji 容器。
class _FloatingEmoji extends ConsumerStatefulWidget {
  final String emoji;
  const _FloatingEmoji({required this.emoji});

  @override
  ConsumerState<_FloatingEmoji> createState() => _FloatingEmojiState();
}

class _FloatingEmojiState extends ConsumerState<_FloatingEmoji>
    with SingleTickerProviderStateMixin, RouteAware {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );

  // 在 didChangeDependencies 中捕获，避免 dispose 时通过 ref 访问（已卸载不安全）。
  RouteObserver<ModalRoute<void>>? _observer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 订阅所在路由的栈顶状态：被其它路由遮盖（didPushNext）时暂停，
    // 遮盖路由弹出（didPopNext）时恢复。
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void>) {
      final observer = ref.read(routeObserverProvider);
      observer.subscribe(this, route);
      _observer = observer;
    }
    _syncAnimation();
  }

  /// 与可见性（TickerMode）+ 路由栈顶状态联动：仅在页面可见且处于栈顶时
  /// 驱动无限浮动动画；被遮盖 / 不可见时停止 controller，避免其持续 repeat
  /// 空转浪费资源（M7）。
  /// didChangeDependencies 会在 TickerMode 变化时被重新调用，从而自动恢复/暂停。
  void _syncAnimation() {
    if (TickerMode.valuesOf(context).enabled) {
      if (!_anim.isAnimating) _anim.repeat(reverse: true);
    } else {
      _anim.stop();
    }
  }

  @override
  void didPushNext() => _anim.stop();

  @override
  void didPopNext() => _syncAnimation();

  @override
  void dispose() {
    _observer?.unsubscribe(this);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 21-ai-aurora-home：暗色下用 auroraGradient 底 + 极光色光晕。
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;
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
          gradient: isDark ? auroraColors?.auroraGradient : null,
          color: isDark ? null : scheme.primaryContainer,
          shape: BoxShape.circle,
          // 暗色极光：欢迎页角色头像（进场第一眼 hero）外裹品牌主色光晕。
          // 21-ai-aurora-home: spread -6 内缩收敛（避免外扩光环与背景对比过大）。
          boxShadow: isDark && auroraColors != null
              ? context.elevationTokens.glow(
                  auroraColors.aurora,
                  opacity: 0.35,
                  blur: 22,
                  spread: -6,
                )
              : context.elevationTokens.glow(
                  scheme.primary,
                  opacity: 0.35,
                  blur: 22,
                ),
        ),
        child: Center(
          child: Text(widget.emoji, style: const TextStyle(fontSize: 36)),
        ),
      ),
    );
  }
}
