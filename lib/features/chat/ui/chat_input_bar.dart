import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon_cta.dart';

/// 输入栏组件。
class ChatInputBar extends StatefulWidget {
  /// 发送回调。返回 [Future] 以便输入栏展示「发送中」状态（2.4 反馈补全）。
  final FutureOr<void> Function(String) onSend;

  /// 外部注入的 [TextEditingController]（可选）。
  ///
  /// 非 null 时复用外部实例（如 [chatInputControllerProvider] 提升的控制器），
  /// dispose 由注入方负责；null 时内部创建并自管生命周期。
  final TextEditingController? controller;

  /// 外部注入的 [FocusNode]（可选）。
  ///
  /// 非 null 时复用外部实例（如 [chatInputFocusProvider] 提升的焦点节点），
  /// 由注入方负责 dispose；null 时 [TextField] 内部自管焦点。
  /// AI 面板收起 / 候选填入后经此把焦点交回输入框、弹出键盘。
  final FocusNode? focusNode;

  /// AI 图标是否可用（AI 已启用且已下载 chat 模型）。不可用时置灰。
  final bool aiAvailable;

  /// AI 面板是否展开（输入框左侧图标据此切换高亮/关闭态）。
  final bool aiPanelOpen;

  /// 点击 AI 图标回调（展开/收起 AI 面板）。为 null 时不渲染图标。
  final VoidCallback? onAiTap;

  /// AI 图标不可用（如未下载聊天模型）时的点击回调（跳转模型下载页）。
  /// 为 null 时不可用时图标纯置灰、无动作。
  final VoidCallback? onAiUnavailableTap;

  const ChatInputBar({
    super.key,
    required this.onSend,
    this.controller,
    this.focusNode,
    this.aiAvailable = false,
    this.aiPanelOpen = false,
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 终极扫尾: TextField 填充 / AI 按钮容器 / 光晕/icon 统一 isDark 守卫派生。
    final auroraColors = theme.extension<AuroraColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final inputBg = isDark
        ? auroraColors.onDeep.withValues(alpha: 0.08)
        : scheme.surfaceContainerHighest;
    final aiBtnBg = isDark
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.surfaceContainerHighest;
    final loadingColor =
        isDark ? auroraColors.aurora : scheme.primary;
    final bottom = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        // 暗色极光主场：与 Scaffold 背景同源（extension<AuroraColors>().seedDeep，随当前调色板），
        // 让输入栏视觉融入背景层，靠 outlineVariant 上边线划分（plan PR1A 后续）。
        // light 模式保持 scheme.surface（stock M3）。
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).extension<AuroraColors>()!.seedDeep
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
              focusNode: widget.focusNode,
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
                fillColor: inputBg,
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
          // M3: 输入字段与 AI 图标间距 8dp
          AppSpacing.gapSm,
          // AI 图标保持在 send 发送按钮左侧（与重构前一致）。
          if (widget.onAiTap != null || widget.onAiUnavailableTap != null)
            Container(
              // M3: FAB mini 40dp
              width: AppSpacing.fabMiniSize,
              height: AppSpacing.fabMiniSize,
              margin: const EdgeInsets.only(bottom: AppSpacing.xs),
              decoration: BoxDecoration(
                color: aiBtnBg,
                shape: BoxShape.circle,
                // AI 可用且面板展开时：品牌色实底高亮，示意「关闭面板」。
                // 展开时 boxShadow 增强；未展开时保持可用微光（终极扫尾已走 aurora）。
                boxShadow: (widget.aiAvailable && widget.aiPanelOpen)
                    ? AppElevation.glow(
                        loadingColor,
                        opacity: 0.5,
                        blur: 16,
                        spread: -4,
                      )
                    : widget.aiAvailable
                        ? AppElevation.glow(loadingColor, opacity: 0.3, blur: 12)
                        : null,
              ),
              child: IconButton(
                tooltip: widget.aiAvailable
                    ? (widget.aiPanelOpen ? '关闭 AI 面板' : 'AI 建议')
                    : '需先下载聊天模型',
                onPressed: widget.aiAvailable
                    ? widget.onAiTap
                    : widget.onAiUnavailableTap,
                icon: Icon(
                  widget.aiAvailable && widget.aiPanelOpen
                      ? Icons.close
                      : Icons.auto_awesome,
                  size: 18,
                  // AI 可用态走 loadingColor（暗色下 aurora）；展开态改用实底对比色。
                  color: widget.aiAvailable
                      ? (widget.aiPanelOpen
                          ? Theme.of(context).colorScheme.onPrimary
                          : loadingColor)
                      : scheme.onSurfaceVariant,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          // M3: AI 图标与发送按钮间距 8dp
          AppSpacing.gapSm,
          NebulaIconCta(
            icon: Icons.send_rounded,
            onTap: _onSend,
            enabled: _hasText,
            isSending: _sending,
            tooltip: '发送',
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          ),
        ],
      ),
    );
  }
}
