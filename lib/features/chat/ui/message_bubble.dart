import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/ui/message_status_icon.dart';

/// 消息气泡组件。
///
/// PERF-08：滚动重建重放动画防护——[Entrance] 在 item 滚出 cacheExtent 再
/// 滚回时会重新 initState 播放入场动画（快速滚动聊天记录连续触发动画是 jank
/// 源）。由调用方（[ChatPage]）用「已入场集合」决定是否包 [Entrance]：仅新增
/// 消息首次入场播放，滚动重建直接渲染本组件。
class MessageBubble extends StatelessWidget {
  final MessageModel message;
  final bool isMine;
  final VoidCallback? onRetry;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = Theme.of(context).extension<AuroraColors>();
    final alignment = isMine
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final bgColor = isMine
        ? scheme.primaryContainer
        : scheme.surfaceContainerHigh;
    // 自己发出的气泡改用极光渐变背景，文字走 bubbleText（深底白字语义）。
    // 注意：不能用 scheme.onPrimary —— 暗色主题下 onPrimary 是深色（近黑），
    // 紫底上黑字对比崩塌（改造前即是黑字）。
    final textColor = isMine ? auroraColors!.bubbleText : scheme.onSurface;
    final borderColor = isMine
        ? scheme.primaryContainer
        : scheme.outlineVariant.withValues(alpha: 0.3);

    // 气泡最大宽度取父约束的 75%：因列表无横向 padding，此处
    // constraints.maxWidth 即全屏宽，等价于原 0.75×屏宽（逐像素一致）。
    // 改用容器相对值后：① 键盘弹起/旋转不再触发 MediaQuery 依赖重建；
    // ② 分屏/窄容器下自适应（性能审查 U3）。
    // 入场微交互（plan）：自己发出 scale 0.8→1 + fadeIn；收到消息
    // slideY(0,1)→0 + fadeIn。Entrance 由调用方（ChatPage）按「已入场集合」
    // 决定是否包裹（PERF-08：滚动重建不重放动画）。
    return LayoutBuilder(
        builder: (_, constraints) {
        final maxBubbleWidth = constraints.maxWidth * 0.75;
        return Padding(
          // M3: 12dp 水平 / 4dp 垂直
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: alignment,
            children: [
              GestureDetector(
                onLongPress: () => _showMenu(context),
                // PERF-09：气泡（渐变 + boxShadow blur 14-16）静态内容包
                // RepaintBoundary——滚动聊天记录时气泡 layer 复用，不再每帧
                // 重绘 GPU 模糊（chat 页列表滚动 jank 的主要剩余源）。
                child: RepaintBoundary(
                  child: Container(
                  constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                  // M3: 16dp 水平 / 12dp 垂直
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  decoration: isMine
                      ? BoxDecoration(
                          // 自己发出的气泡：气泡专用渐变（seed → 亮紫派生）+ 光晕，
                          // 呼应品牌语言。bubbleGradient 两端均亮于 seedDeep 背景，
                          // 避免 auroraGradient 在右对齐气泡右下角融入背景、白字清晰。
                          gradient: auroraColors!.bubbleGradient,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(AppSpacing.radiusLg),
                            topRight: Radius.circular(AppSpacing.radiusLg),
                            bottomLeft: Radius.circular(AppSpacing.radiusLg),
                            bottomRight: Radius.circular(AppSpacing.xs),
                          ),
                          boxShadow: context.elevationTokens.glow(
                            auroraColors.aurora,
                            opacity: 0.35,
                            blur: 16,
                          ),
                        )
                      : BoxDecoration(
                          color: bgColor,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(AppSpacing.radiusLg),
                            topRight: Radius.circular(AppSpacing.radiusLg),
                            bottomLeft: Radius.circular(AppSpacing.xs),
                            bottomRight: Radius.circular(AppSpacing.radiusLg),
                          ),
                          border: Border.all(color: borderColor, width: 0.5),
                          // 中庸版：对方气泡保持中性填充，仅补极弱极光光晕呼应主题，
                          // 不抢我方渐变、不破坏「我 vs 对方」层级。
                          boxShadow: context.elevationTokens.glow(
                            auroraColors!.aurora,
                            opacity: 0.1,
                            blur: 14,
                            spread: 0,
                          ),
                        ),
                  child: Text(
                    message.content,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: textColor,
                      height: 1.4,
                    ),
                  ),
                ),
                ), // RepaintBoundary
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatTime(message.clientTs),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (isMine) ...[
                    AppSpacing.gapXs,
                    MessageStatusIcon(
                      localId: message.localId,
                      status: message.status,
                      onRetry: onRetry,
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
        },
    );
  }

  /// 长按气泡弹出操作菜单。
  ///
  /// 当前仅「复制」。撤回 / 删除等项待对应后端接口就绪后，在 [items] 中追加
  /// [NebulaMenuItem] 即可，菜单框架无需改动。
  Future<void> _showMenu(BuildContext context) => NebulaSheet.menu(
    context,
    items: [
      NebulaMenuItem(
        icon: Icons.copy,
        title: '复制',
        onTap: () => _copy(context),
      ),
    ],
  );

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: message.content));
    if (context.mounted) {
      TopNotification.showSuccessCtx(context, '已复制');
    }
  }

  String _formatTime(int ts) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
