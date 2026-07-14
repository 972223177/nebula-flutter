import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../../../core/widgets/top_notification.dart';
import '../data/models/message_model.dart';
import 'message_status_icon.dart';

/// 消息气泡组件。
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
    final alignment = isMine
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final bgColor = isMine
        ? scheme.primaryContainer
        : scheme.surfaceContainerHigh;
    final textColor = isMine ? scheme.onPrimaryContainer : scheme.onSurface;
    final borderColor = isMine
        ? scheme.primaryContainer
        : scheme.outlineVariant.withValues(alpha: 0.3);

    // 气泡最大宽度取父约束的 75%：因列表无横向 padding，此处
    // constraints.maxWidth 即全屏宽，等价于原 0.75×屏宽（逐像素一致）。
    // 改用容器相对值后：① 键盘弹起/旋转不再触发 MediaQuery 依赖重建；
    // ② 分屏/窄容器下自适应（性能审查 U3）。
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
                child: Container(
                  constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                  // M3: 16dp 水平 / 12dp 垂直
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(AppSpacing.radiusLg),
                      topRight: const Radius.circular(AppSpacing.radiusLg),
                      bottomLeft: Radius.circular(
                        isMine ? AppSpacing.radiusLg : AppSpacing.xs,
                      ),
                      bottomRight: Radius.circular(
                        isMine ? AppSpacing.xs : AppSpacing.radiusLg,
                      ),
                    ),
                    border: Border.all(color: borderColor, width: 0.5),
                  ),
                  child: Text(
                    message.content,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: textColor,
                      height: 1.4,
                    ),
                  ),
                ),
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
