import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon_cta.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/input_sanitizer.dart'
    show InputSanitizer, InputRejectedException;

/// 输入栏组件（禁用门控 + 发送/停止按钮）。
class AiInputBar extends StatefulWidget {
  final FutureOr<void> Function(String) onSend;
  final VoidCallback? onStop;
  final bool disabled;

  const AiInputBar({
    super.key,
    required this.onSend,
    this.onStop,
    this.disabled = false,
  });

  @override
  State<AiInputBar> createState() => _AiInputBarState();
}

class _AiInputBarState extends State<AiInputBar> {
  final _controller = TextEditingController();
  bool _hasText = false;
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onSend() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || widget.disabled) return;
    // P7-T4 修复：发送前净化（与 AIAssistantNotifier.sendMessage 复用同一
    // InputSanitizer，避免两套规则漂移），剥离 Llama 控制 token / 超长截断。
    // 净化后变空或触发 InputRejectedException（如纯控制 token），与现有空消息
    // 早退行为一致，静默返回。
    String sanitized;
    try {
      sanitized = InputSanitizer().validate(text);
    } on InputRejectedException {
      return;
    }
    if (sanitized.isEmpty || _sending || widget.disabled) return;

    setState(() => _sending = true);
    try {
      await widget.onSend(sanitized);
      // P7-T4 竞态修复：await 期间 widget 可能已被 dispose（页面导航离开/会话
      // 切换/父级重建），此时 _controller 已 dispose，再 clear() 会抛
      // "TextEditingController was used after being disposed" 崩溃。
      // 须在 await 后先判 mounted 再访问资源（与 finally 守卫一致）。
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _controller.clear();
      setState(() => _hasText = false);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;
    // 终极扫尾补: TextField fillColor 走 isDark 派生（暗色下 onDeep@0.08 与
    // 极光场协调；light 保持 M3 规范 surfaceContainerHighest）。
    final inputBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.08)
        : scheme.surfaceContainerHighest;

    // bottom 安全区由外层 SafeArea(top: false) 处理，此处不再读取
    // MediaQuery.padding.bottom，避免与 SafeArea 重复计算导致底部过高留白。
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 21-ai-aurora-home：暗色下用 1.5px 极光渐变线替代原 outlineVariant 上边线，
        // 与 AppBar 顶部线呼应，夹出极简科技感。
        if (isDark && auroraColors != null)
          Container(
            height: 1.5,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: auroraColors.auroraGradient,
            ),
          ),
        Container(
          decoration: BoxDecoration(
            // 暗色极光主场：与 Scaffold 背景同源（extension<AuroraColors>().seedDeep，随当前调色板），
            // 让输入栏视觉融入背景层，靠上方的极光渐变线划分。
            // light 模式保持 scheme.surface（stock M3）。
            // 21-ai-aurora-home: 强解 isDark 必有（AppTheme 始终注册 AuroraColors 扩展）。
            color: isDark
                ? auroraColors!.seedDeep
                : scheme.surface,
          ),
          padding: const EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.sm,
            top: AppSpacing.sm,
            bottom: AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      enabled: !widget.disabled,
                      maxLines: 5,
                      minLines: 1,
                      textInputAction: TextInputAction.send,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
                      decoration: InputDecoration(
                        hintText: widget.disabled ? '助手正在回复中...' : '输入消息...',
                        hintStyle: TextStyle(
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: widget.disabled ? 0.4 : 0.6,
                          ),
                        ),
                        filled: true,
                        fillColor: inputBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                      ),
                      onChanged: (v) =>
                          setState(() => _hasText = v.trim().isNotEmpty),
                      onSubmitted: widget.disabled ? null : (_) => _onSend(),
                    ),
                  ),
                  AppSpacing.gapSm,
                  // 发送按钮
                  NebulaIconCta(
                    icon: Icons.send_rounded,
                    onTap: _onSend,
                    enabled: _hasText && !widget.disabled,
                    isSending: _sending,
                    tooltip: '发送',
                    margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                  ),
                ],
              ),
              if (widget.disabled && widget.onStop != null) ...[
                AppSpacing.gapSm,
                TextButton.icon(
                  onPressed: widget.onStop,
                  icon: Icon(Icons.stop, size: AppIconSize.xs, color: scheme.error),
                  label: Text(
                    '停止生成',
                    style: Theme.of(
                      context,
                    ).textTheme.labelSmall?.copyWith(color: scheme.error),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
