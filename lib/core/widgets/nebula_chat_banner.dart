import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/notice_box.dart';

/// 聊天横幅类型枚举。
enum ChatBannerType {
  /// 首屏同步失败，errorContainer + cloud_off + 内联重试。
  syncError,

  /// 历史加载中，tertiaryContainer + CircularProgressIndicator。
  loading,

  /// 历史加载失败，errorContainer + error_outline + onRetry。
  error,

  /// OOM 警告，委托 NoticeBox 渲染（warning/critical 两种子状态）。
  oom,
}

/// 聊天横幅组件 — 枚举驱动，纯 StatelessWidget（dumb），不 watch 任何 Provider。
///
/// 四种类型：
/// - [ChatBannerType.syncError]：首屏同步失败，含重试按钮。
/// - [ChatBannerType.loading]：历史加载中，仅显示加载指示器。
/// - [ChatBannerType.error]：历史加载失败，含重试按钮。
/// - [ChatBannerType.oom]：内存警告/严重，委托 [NoticeBox] 渲染。
///
/// 入场动画（D-17-05）：[SlideTransition](from top) + [FadeTransition] + [AnimatedSize]，
/// [MediaQuery.disableAnimations] 为 true 时跳过所有动画。
///
/// 用法：
/// ```dart
/// NebulaChatBanner.banner(
///   type: ChatBannerType.syncError,
///   message: syncError,
///   onRetry: () => notifier.retrySync(),
/// )
/// ```
class NebulaChatBanner extends StatelessWidget {
  /// 横幅类型。
  final ChatBannerType type;

  /// 横幅消息文本。
  final String message;

  /// 重试回调（syncError/error 类型使用）。
  final VoidCallback? onRetry;

  /// 关闭按钮回调（oom 类型使用）。
  final VoidCallback? onDismiss;

  /// 释放内存回调（oom critical 类型使用）。
  final VoidCallback? onRecover;

  const NebulaChatBanner.banner({
    super.key,
    required this.type,
    required this.message,
    this.onRetry,
    this.onDismiss,
    this.onRecover,
  });

  @override
  Widget build(BuildContext context) {
    return _BannerEntrance(
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    return switch (type) {
      ChatBannerType.syncError => _buildSyncError(context),
      ChatBannerType.loading => _buildLoading(context),
      ChatBannerType.error => _buildError(context),
      ChatBannerType.oom => _buildOom(context),
    };
  }

  Widget _buildSyncError(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      color: scheme.errorContainer,
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined, size: 18, color: scheme.onErrorContainer),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重试'),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoading(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final aurora = theme.extension<AuroraColors>();
    // 暗色极光：底色走 NoticeBox.warning 同款 onDeep@0.12，spinner 色 onDeep；
    // light 保持 M3 tertiaryContainer。
    final bg = isDark && aurora != null
        ? aurora.onDeep.withValues(alpha: 0.12)
        : scheme.tertiaryContainer;
    final fg = isDark && aurora != null
        ? aurora.onDeep
        : scheme.onTertiaryContainer;
    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Center(
        child: CircularProgressIndicator(
          strokeWidth: 3,
          valueColor: AlwaysStoppedAnimation<Color>(fg),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重试'),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOom(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    final isCritical = message.contains('严重不足');
    return NoticeBox(
      type: isCritical ? NoticeType.error : NoticeType.warning,
      variant: NoticeVariant.banner,
      icon: isCritical ? Icons.warning_amber : Icons.memory,
      message: message,
      actions: [
        TextButton(
          onPressed: onDismiss ?? () {},
          style: TextButton.styleFrom(
            foregroundColor: isCritical
                ? scheme.onErrorContainer
                : (isDark && auroraColors != null
                    ? auroraColors.onDeep
                    : scheme.onTertiaryContainer),
            minimumSize: const Size(64, AppSpacing.textButtonHeight),
          ),
          child: const Text('关闭'),
        ),
        if (isCritical)
          FilledButton(
            onPressed: onRecover ?? () {},
            style: FilledButton.styleFrom(
              foregroundColor: isCritical ? scheme.onErrorContainer : null,
              minimumSize: const Size(64, AppSpacing.textButtonHeight),
            ),
            child: const Text('释放内存'),
          ),
      ],
    );
  }
}

/// 横幅入场动画包装器（D-17-05）。
///
/// 使用 [SlideTransition]（from top）+ [FadeTransition] + [AnimatedSize]。
/// 同时播放：slide（150ms, fastOutSlowIn）先结束，fade（250ms, easeIn）稍后淡入完成。
/// [MediaQuery.disableAnimations] 为 true 时跳过所有动画，瞬时渲染。
class _BannerEntrance extends StatefulWidget {
  final Widget child;

  const _BannerEntrance({required this.child});

  @override
  State<_BannerEntrance> createState() => _BannerEntranceState();
}

class _BannerEntranceState extends State<_BannerEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _slide = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.6, curve: Curves.fastOutSlowIn),
    ));
    _fade = Tween<double>(begin: 0, end: 1).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeIn,
    ));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final disableAnimations = MediaQuery.of(context).disableAnimations;
      if (disableAnimations) {
        _controller.value = 1; // 跳到结束态
      } else {
        _controller.duration = AppMotion.medium; // 250ms — slide(150ms via Interval 0.6) + fade(250ms)
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    if (disableAnimations) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, child) => SlideTransition(
        position: _slide,
        child: FadeTransition(opacity: _fade, child: child),
      ),
      child: AnimatedSize(
        duration: AppMotion.fast,
        curve: Curves.fastOutSlowIn,
        child: widget.child,
      ),
    );
  }
}
