import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 语义通知块：统一的「语义色容器 + 图标 + 文案 + 可选动作」展示组件。
///
/// 取代各 feature 内逐字重复的 errorContainer/tertiaryContainer 提示块
/// （如 AI 错误行、模型下载状态、OOM 横幅、网络断连横幅）。颜色走
/// [ColorScheme]，禁止硬编码；圆角/间距走 [AppSpacing]。
///
/// 两种变体：
/// - [NoticeVariant.block]（默认）：圆角块、无边框，适用于列表/卡片内联提示。
/// - [NoticeVariant.banner]：全宽、底部细分隔线，适用于页面顶部持久横幅。
enum NoticeType { error, warning, info, success }

/// 通知块视觉变体。
enum NoticeVariant { block, banner }

class NoticeBox extends StatelessWidget {
  /// 语义类型，决定容器配色。
  final NoticeType type;

  /// 视觉变体，默认 [NoticeVariant.block]。
  final NoticeVariant variant;

  /// 前置图标（可选）。
  final IconData? icon;

  /// 提示文案。
  final String message;

  /// 末尾动作按钮（重试/关闭/释放内存等），由调用方控制样式。
  final List<Widget>? actions;

  const NoticeBox({
    super.key,
    required this.type,
    this.variant = NoticeVariant.block,
    this.icon,
    required this.message,
    this.actions,
  });

  Color _bg(BuildContext context, ColorScheme s) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    return switch (type) {
      NoticeType.error => s.errorContainer,
      NoticeType.warning => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.12)
          : s.tertiaryContainer,
      NoticeType.info => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.12)
          : s.secondaryContainer,
      // 本应用无独立 success 容器色，暗色下与 warning 同源（onDeep@0.12），
      // light 沿用 tertiaryContainer（与 warning 同源，与原 model_download_card
      // 的「已下载完成」配色一致）。
      NoticeType.success => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.12)
          : s.tertiaryContainer,
    };
  }

  Color _fg(BuildContext context, ColorScheme s) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    return switch (type) {
      NoticeType.error => s.onErrorContainer,
      NoticeType.warning => isDark && auroraColors != null
          ? auroraColors.onDeep
          : s.onTertiaryContainer,
      NoticeType.info => isDark && auroraColors != null
          ? auroraColors.onDeep
          : s.onSecondaryContainer,
      NoticeType.success => isDark && auroraColors != null
          ? auroraColors.onDeep
          : s.onTertiaryContainer,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bg = _bg(context, scheme);
    final fg = _fg(context, scheme);

    final children = <Widget>[];
    if (icon != null) {
      children.add(NebulaIcon.semantic(icon, AppIconSemanticSize.small, color: fg));
      children.add(AppSpacing.gapSm);
    }
    children.add(
      Expanded(
        child: Text(
          message,
          style: textTheme.bodyMedium?.copyWith(color: fg),
        ),
      ),
    );
    for (final action in actions ?? const <Widget>[]) {
      children.add(AppSpacing.gapSm);
      children.add(action);
    }

    final isBlock = variant == NoticeVariant.block;
    return Container(
      width: variant == NoticeVariant.banner ? double.infinity : null,
      padding: variant == NoticeVariant.banner
          ? const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            )
          : const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: isBlock ? BorderRadius.circular(AppSpacing.radiusMd) : null,
        // block 变体保持无边框（契约：圆角块），改用同色柔光晕替代暗色下不可见硬投影。
        border: isBlock
            ? null
            : Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.3),
                ),
              ),
        boxShadow: isBlock ? context.elevationTokens.glow(fg, opacity: 0.1, blur: 16) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
