import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/aurora_colors.dart';

/// 输入栏组件。
class ChatInputBar extends StatefulWidget {
  /// 发送回调。返回 [Future] 以便输入栏展示「发送中」状态（2.4 反馈补全）。
  final FutureOr<void> Function(String) onSend;

  /// 外部注入的 [TextEditingController]（可选）。
  ///
  /// 非 null 时复用外部实例（如 [chatInputControllerProvider] 提升的控制器），
  /// dispose 由注入方负责；null 时内部创建并自管生命周期。
  final TextEditingController? controller;

  /// AI 图标是否可用（AI 已启用且已下载 chat 模型）。不可用时置灰。
  final bool aiAvailable;

  /// 点击 AI 图标回调（弹出 AI 建议半屏面板）。为 null 时不渲染图标。
  final VoidCallback? onAiTap;

  /// AI 图标不可用（如未下载聊天模型）时的点击回调（跳转模型下载页）。
  /// 为 null 时不可用时图标纯置灰、无动作。
  final VoidCallback? onAiUnavailableTap;

  const ChatInputBar({
    super.key,
    required this.onSend,
    this.controller,
    this.aiAvailable = false,
    this.onAiTap,
    this.onAiUnavailableTap,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  late final TextEditingController _controller;
  bool _ownsController = false;
  bool _hasText = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = TextEditingController();
      _ownsController = true;
    }
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  /// 只读访问内部/外部控制器（供上层经提升 Provider 写入，替代 GlobalKey 跨层）。
  TextEditingController get controller => _controller;

  Future<void> _onSend() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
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
    final bottom = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        // 暗色极光主场：与 Scaffold 背景同源（AuroraColors.dark.seedDeep），
        // 让输入栏视觉融入背景层，靠 outlineVariant 上边线划分（plan PR1A 后续）。
        // light 模式保持 scheme.surface（stock M3）。
        color: Theme.of(context).brightness == Brightness.dark
            ? (Theme.of(context).extension<AuroraColors>() ?? AuroraColors.dark).seedDeep
            : scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      // M3: 输入栏 12dp 左 / 8dp 右 / 8dp 上 / 8dp + 安全区下
      padding: EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.sm,
        top: AppSpacing.sm,
        bottom: bottom + AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              maxLines: 5,
              minLines: 1,
              // 回车=发送（IM 惯例），与 onSubmitted 语义一致，避免 newline 下
              // 部分输入法「既换行又发送 / 回车被拦截为发送而非换行」的语义冲突（1.9）。
              textInputAction: TextInputAction.send,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: '输入消息...',
                hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                filled: true,
                fillColor: scheme.surfaceContainerHighest,
                // M3: 输入字段 24dp 圆角 (full round for compact chat input)
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.xl),
                  borderSide: BorderSide.none,
                ),
                // M3: 16dp 水平 / 12dp 垂直
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
              ),
              onChanged: (v) => setState(() => _hasText = v.trim().isNotEmpty),
              onSubmitted: (_) => _onSend(),
            ),
          ),
          // M3: 输入字段与发送按钮间距 8dp
          AppSpacing.gapSm,
          if (widget.onAiTap != null || widget.onAiUnavailableTap != null)
            Container(
              // M3: FAB mini 40dp
              width: AppSpacing.fabMiniSize,
              height: AppSpacing.fabMiniSize,
              margin: const EdgeInsets.only(bottom: AppSpacing.xs),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                shape: BoxShape.circle,
                // AI 可用时给品牌主色微光，引导用户使用 AI 建议。
                boxShadow: widget.aiAvailable
                    ? AppElevation.glow(scheme.primary, opacity: 0.3, blur: 12)
                    : null,
              ),
              child: IconButton(
                tooltip: widget.aiAvailable ? 'AI 建议' : '需先下载聊天模型',
                onPressed: widget.aiAvailable
                    ? widget.onAiTap
                    : widget.onAiUnavailableTap,
                icon: Icon(
                  Icons.auto_awesome,
                  size: 18,
                  color: widget.aiAvailable
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          AppSpacing.gapSm,
          Container(
            // M3: FAB mini 40dp
            width: AppSpacing.fabMiniSize,
            height: AppSpacing.fabMiniSize,
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
            decoration: _hasText || _sending
                ? BoxDecoration(
                    // 发送按钮（激活）改用极光渐变 + 光晕，呼应品牌语言。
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
              tooltip: '发送',
              onPressed: _sending || !_hasText ? null : () => _onSend(),
              // 发送中背景是极光渐变（#5B5BD6 → #7B5CF0 → #00B8A9 均为亮色），
              // `onPrimary` 在暗色极光下是深紫（L≈0.03），在靛蓝/亮紫段几乎
              // 不可见。改用白色 spinner，圆形线段在三个亮色段上都能保持可见。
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
    );
  }
}
