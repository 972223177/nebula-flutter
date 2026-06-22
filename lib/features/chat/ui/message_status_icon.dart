import 'package:flutter/material.dart';

import '../data/models/message_model.dart';

/// 消息状态图标。
class MessageStatusIcon extends StatelessWidget {
  final MessageStatus status;

  const MessageStatusIcon({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return switch (status) {
      MessageStatus.sending => const SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      MessageStatus.sent => Icon(Icons.check, size: 12, color: theme.colorScheme.onSurfaceVariant),
      MessageStatus.delivered => Icon(Icons.done_all, size: 12, color: theme.colorScheme.onSurfaceVariant),
      MessageStatus.read => Icon(Icons.done_all, size: 12, color: theme.colorScheme.primary),
      MessageStatus.failed => Icon(Icons.error_outline, size: 12, color: theme.colorScheme.error),
    };
  }
}
