import 'package:flutter/material.dart';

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
    final alignment = isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final bgColor =
        isMine ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final textColor =
        isMine ? scheme.onPrimaryContainer : scheme.onSurface;
    final borderColor =
        isMine ? scheme.primaryContainer : scheme.outlineVariant.withValues(alpha: 0.3);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Column(
        crossAxisAlignment: alignment,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isMine ? 18 : 6),
                bottomRight: Radius.circular(isMine ? 6 : 18),
              ),
              border: Border.all(color: borderColor, width: 0.5),
            ),
            child: Text(
              message.content,
              style: TextStyle(color: textColor, fontSize: 15, height: 1.4),
            ),
          ),
          const SizedBox(height: 2),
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
                const SizedBox(width: 4),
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
  }

  String _formatTime(int ts) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
