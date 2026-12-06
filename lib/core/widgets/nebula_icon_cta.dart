import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/nebula_spring_effect.dart';

/// 通用图标 CTA 按钮（CTA-02）：配置化图标按钮 + 弹簧回弹 + 多状态。
///
/// **设计意图**：
/// - 替换 `chat_input_bar` / `ai_input_bar` 的内联发送按钮，统一图标 CTA 渲染；
/// - 支持三态：active（auroraGradient + glow）、disabled（surfaceContainerHighest +
///   onSurfaceVariant）、sending（auroraGradient + CircularProgressIndicator）；
/// - 包裹 [NebulaSpringEffect] 实现物理弹簧按压缩放（0.95 ↔ 1.0）；
/// - **dumb 约束（D-13-03）**：不耦合 GoRouter / Riverpod，不管理 `_hasText`
///   等输入状态，由调用方通过 `enabled` / `isSending` 参数控制。
///
/// **使用场景**：聊天输入栏发送按钮、AI 输入栏发送按钮、或其他需要图标
/// 圆形/圆角矩形按钮的场合。
///
/// **注意**：
/// - 不 import `app_colors.dart`（D-01, INJECT-05）：颜色全经 AuroraColors 扩展取用；
/// - 发送中状态不响应 `onTap`（由 `effectiveEnabled` 门控）。
class NebulaIconCta extends StatelessWidget {
  /// 图标（发送中时被 [CircularProgressIndicator] 替代）。
  final IconData icon;

  /// 点击回调（`enabled == true && isSending == false` 时触发）。
  final VoidCallback onTap;

  /// 按钮尺寸（宽高一致，默认 `AppSpacing.fabMiniSize` = 40dp）。
  final double size;

  /// 是否启用（由调用方控制，通常映射 `_hasText`）。
  final bool enabled;

  /// 是否正在发送（显示 spinner 替代 icon，且不响应点击）。
  final bool isSending;

  /// 工具提示文本。
  final String? tooltip;

  /// 按钮形状（`BoxShape.circle` 或 `BoxShape.rectangle`）。
  final BoxShape shape;

  /// 外间距（用于与同一 Row 中其他 CTA 按钮保持同一基线对齐）。
  /// 典型场景：聊天输入栏 AI 按钮 + 发送按钮需在同一垂直位置。
  final EdgeInsetsGeometry margin;

  const NebulaIconCta({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = AppSpacing.fabMiniSize,
    this.enabled = true,
    this.isSending = false,
    this.tooltip,
    this.shape = BoxShape.circle,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final aurora = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final effectiveEnabled = enabled && !isSending;
    final isActive = effectiveEnabled;
    // 终极扫尾: 暗色下禁用态底色走 onDeep@0.16 与极光场协调；light 保持 M3 规范
    // surfaceContainerHighest（中性灰容器）。扩展缺省时回落 scheme，不强解。
    final disabledColor = (isDark && aurora != null)
        ? aurora.onDeep.withValues(alpha: 0.16)
        : scheme.surfaceContainerHighest;
    // 暗色下光晕/spinner 走 auroraColors.aurora（与 P3 一致），light 保持 scheme.primary。
    final loadingColor =
        (isDark && aurora != null) ? aurora.aurora : scheme.primary;
    final activeGradient = aurora?.auroraGradient ??
        LinearGradient(colors: <Color>[scheme.primary, scheme.primary]);

    return NebulaSpringEffect(
      onTap: effectiveEnabled ? onTap : () {},
      child: Container(
        margin: margin,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: shape == BoxShape.rectangle
              ? BorderRadius.circular(AppSpacing.radiusSm)
              : null,
          gradient: isActive ? activeGradient : null,
          color: isActive ? null : disabledColor,
          boxShadow: isActive
              ? context.elevationTokens.glow(
                  loadingColor,
                  opacity: 0.4,
                  blur: 14,
                )
              : null,
        ),
        alignment: Alignment.center,
        child: Tooltip(
          message: tooltip ?? '',
          child: isSending
              ? SizedBox(
                  width: size * 0.45,
                  height: size * 0.45,
                  // 终极扫尾: 发送中 spinner 走 loadingColor（暗色下 auroraColors.aurora），
                  // light 保持 scheme.primary。背景是 aurora 渐变时 white 仍可读。
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: loadingColor,
                  ),
                )
              : Icon(
                  icon,
                  size: AppIconSize.sm,
                  color: isActive
                      ? scheme.onPrimary
                      : scheme.onSurfaceVariant,
                ),
        ),
      ),
    );
  }
}
