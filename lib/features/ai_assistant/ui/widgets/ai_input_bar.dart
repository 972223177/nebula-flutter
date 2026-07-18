import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_icon_size.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/aurora_colors.dart';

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
    setState(() => _sending = true);
    try {
      await widget.onSend(text);
      HapticFeedback.lightImpact();
      _controller.clear();
      setState(() => _hasText = false);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // bottom 安全区由外层 SafeArea(top: false) 处理，此处不再读取
    // MediaQuery.padding.bottom，避免与 SafeArea 重复计算导致底部过高留白。
    return Container(
      decoration: BoxDecoration(
        // 暗色极光主场：与 Scaffold 背景同源（AuroraColors.dark.seedDeep），
        // 让输入栏视觉融入背景层，靠 outlineVariant 上边线划分（plan PR1A 后续）。
        // light 模式保持 scheme.surface（stock M3）。
        color: Theme.of(context).brightness == Brightness.dark
            ? (Theme.of(context).extension<AuroraColors>() ?? AuroraColors.dark).seedDeep
            : scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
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
                    fillColor: scheme.surfaceContainerHighest,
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
              // 发送/停止按钮
              Container(
                width: AppSpacing.fabMiniSize,
                height: AppSpacing.fabMiniSize,
                margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                decoration: _hasText && !widget.disabled
                    ? BoxDecoration(
                        // 发送按钮（激活）改用极光渐变 + 光晕，呼应聊天发送按钮。
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: AppColors.auroraGradient,
                        ),
                        shape: BoxShape.circle,
                        boxShadow: AppElevation.glow(
                          AppColors.aurora,
                          opacity: 0.4,
                          blur: 14,
                        ),
                      )
                    : BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                child: IconButton(
                  onPressed: _hasText && !widget.disabled && !_sending
                      ? () => _onSend()
                      : null,
                  // 发送中背景是极光渐变（亮色三段），`onPrimary` 是暗色深紫，
                  // 在靛蓝/亮紫段对比度低。改用白色 spinner，圆形线段在三个
                  // 亮色段上都能保持可见（详见 chat_input_bar 同款注释）。
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          Icons.send_rounded,
                          size: 18,
                          color: _hasText
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                        ),
                  padding: EdgeInsets.zero,
                ),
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
    );
  }
}
