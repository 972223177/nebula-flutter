import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_icon_size.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/aurora_colors.dart';
import '../../../../core/widgets/nebula_icon_cta.dart';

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
        // 暗色极光主场：与 Scaffold 背景同源（extension<AuroraColors>().seedDeep，随当前调色板），
        // 让输入栏视觉融入背景层，靠 outlineVariant 上边线划分（plan PR1A 后续）。
        // light 模式保持 scheme.surface（stock M3）。
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).extension<AuroraColors>()!.seedDeep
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
    );
  }
}
