import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/generating_markdown_body.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/latex_protect.dart';

/// AI 消息气泡（左对齐，Markdown 渲染）。纯展示组件，不含动画逻辑；
/// 生成态光标由 [GeneratingMarkdownBody] 独立持有。
class AiMessageBubble extends StatefulWidget {
  final String content;
  final bool isGenerating;
  final bool showActions;
  final String roleIcon;
  final VoidCallback? onRegenerate;

  const AiMessageBubble({
    super.key,
    required this.content,
    this.isGenerating = false,
    this.showActions = false,
    this.roleIcon = '🤖',
    this.onRegenerate,
  });

  @override
  State<AiMessageBubble> createState() => _AiMessageBubbleState();
}

class _AiMessageBubbleState extends State<AiMessageBubble> {
  /// 非生成态 MarkdownBody 缓存（PERF-03）：
  /// content + theme 未变时复用同一实例——Flutter element reconciliation
  /// 对 identical widget 实例跳过子树重建，避免历史消息在 state 切换
  /// （AiGenerating↔AiReady）时被反复全量 Markdown 解析。
  MarkdownBody? _cachedBody;
  String? _cachedContent;
  ThemeData? _cachedTheme;

  /// styleSheet 缓存（PERF-07）：由 theme 派生，theme 未变时每次 build 重建
  /// （含 copyWith/BoxDecoration 构造）是纯浪费——生成态 50ms 节流下每窗口
  /// 一次，历史消息缓存命中路径也已跳过。按 theme identity 缓存。
  MarkdownStyleSheet? _cachedStyleSheet;
  ThemeData? _cachedStyleSheetTheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 21-ai-aurora-home：暗色下用 onDeep 派生气泡背景/文字 + 终端提示符。
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头像
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.lg),
            child: NebulaAvatar(
              radius: 14,
              glowOpacity: 0.4,
              glowBlur: 16,
              glowSpread: 0,
              initials: widget.roleIcon,
              textStyle: const TextStyle(fontSize: 14),
            ),
          ),
          AppSpacing.gapSm,
          // 气泡
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              margin: const EdgeInsets.only(right: AppSpacing.xxl),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                // 暗色下用 onDeep @ 0.08 极简浮起，light 保持 stock M3。
                color: isDark
                    ? auroraColors?.onDeep.withValues(alpha: 0.08)
                    : scheme.surfaceContainerHighest,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppSpacing.radiusMd),
                  topRight: Radius.circular(AppSpacing.radiusMd),
                  bottomRight: Radius.circular(AppSpacing.radiusMd),
                  bottomLeft: Radius.circular(AppSpacing.radiusXs),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 21-ai-aurora-home：暗色下加 `>` 终端提示符，传达"AI 响应"语义。
                  if (isDark && auroraColors != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Text(
                        '>',
                        style: TextStyle(
                          color:
                              auroraColors.aurora.withValues(alpha: 0.5),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  _messageContent(theme, scheme, isDark, auroraColors),
                  if (widget.showActions) ...[
                    AppSpacing.gapXs,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ActionButton(
                          icon: Icons.copy,
                          label: '复制',
                          color: isDark
                              ? (auroraColors?.onDeep ?? scheme.onSurfaceVariant)
                              : scheme.onSurfaceVariant,
                          onTap: () {
                            Clipboard.setData(
                                ClipboardData(text: widget.content));
                            HapticFeedback.lightImpact();
                            // 与 chat 气泡复制反馈一致：全局 TopNotification。
                            if (context.mounted) {
                              TopNotification.showSuccessCtx(context, '已复制');
                            }
                          },
                        ),
                        AppSpacing.gapXs,
                        if (widget.onRegenerate != null)
                          _ActionButton(
                            icon: Icons.refresh,
                            label: '重新生成',
                            color: isDark
                                ? (auroraColors?.onDeep ?? scheme.onSurfaceVariant)
                                : scheme.onSurfaceVariant,
                            onTap: widget.onRegenerate!,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 消息正文：生成态用 [GeneratingMarkdownBody]（自带光标动画），
  /// 否则用纯 [MarkdownBody]。styleSheet 在此集中构建，两分支共用。
  ///
  /// PERF-03：非生成态复用缓存的 [MarkdownBody] 实例（content + theme 未变时），
  /// 跳过整棵 Markdown 子树的 rebuild/re-parse——历史消息不再随 state 切换
  /// （生成开始/结束）反复全量解析。
  Widget _messageContent(
    ThemeData theme,
    ColorScheme scheme,
    bool isDark,
    AuroraColors? auroraColors,
  ) {
    final onSurface = isDark
        ? (auroraColors?.onDeep ?? scheme.onSurface)
        : scheme.onSurface;
    final codeBg = isDark
        ? (auroraColors?.onDeep.withValues(alpha: 0.06) ??
            scheme.surfaceContainerHighest)
        : scheme.surfaceContainerHighest;
    // PERF-07：theme 未变时复用缓存的 styleSheet（避免每 build 重建 copyWith/
    // BoxDecoration）。isDark/auroraColors 均派生自 theme，theme identity 未变
    // 则三者一致，缓存安全。
    var styleSheet = _cachedStyleSheet;
    if (_cachedStyleSheetTheme != theme) {
      styleSheet = MarkdownStyleSheet(
        p: theme.textTheme.bodyLarge?.copyWith(color: onSurface),
        code: theme.textTheme.bodyMedium?.copyWith(
          color: isDark ? auroraColors?.aurora : scheme.primary,
          backgroundColor: codeBg,
        ),
        codeblockDecoration: BoxDecoration(
          color: isDark
              ? (auroraColors?.onDeep.withValues(alpha: 0.06) ??
                  scheme.surfaceContainerLow)
              : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        ),
      );
      _cachedStyleSheet = styleSheet;
      _cachedStyleSheetTheme = theme;
    }

    // PERF-07：缓存命中检查在 protectLatex 之前——历史消息 rebuild 时若
    // content+theme 未变，直接复用缓存 MarkdownBody，跳过整段正则保护
    // （protectLatex 对长文本是 O(n) 的 RegExp replaceAllMapped，每 build 白跑
    // 是隐藏 jank 源）。protectLatex 是纯函数，原始 content 相同则 safeContent
    // 必相同，故缓存 key 存原始 content 即可。
    if (!widget.isGenerating &&
        _cachedBody != null &&
        _cachedContent == widget.content &&
        _cachedTheme == theme) {
      return _cachedBody!;
    }
    // 方案 B：渲染前保护 LaTeX 反斜杠，避免 `\frac` 被 markdown 转义吃成乱码。
    final safeContent = protectLatex(widget.content);
    if (widget.isGenerating) {
      return GeneratingMarkdownBody(
        content: safeContent,
        styleSheet: styleSheet!,
      );
    }
    _cachedBody = MarkdownBody(
      selectable: true,
      data: safeContent,
      styleSheet: styleSheet!,
    );
    _cachedContent = widget.content;
    _cachedTheme = theme;
    return _cachedBody!;
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: color),
      label: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      ),
    );
  }
}
