import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 会话列表中的 AI 助手虚拟条目（固定第 1 条，M3 tonal 风格）。
class AiAssistantEntryTile extends StatelessWidget {
  final VoidCallback onTap;

  /// 是否处于准备/加载态：为 true 时禁用点击并展示进度指示，提示用户正在准备。
  final bool loading;

  const AiAssistantEntryTile({
    super.key,
    required this.onTap,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: ListTile(
        leading: CircleAvatar(
          radius: 26,
          backgroundColor: scheme.primaryContainer,
          child: const Text('🤖', style: TextStyle(fontSize: 22)),
        ),
        title: Text(
          'Nebula 助手',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(
          '你的 AI 聊天伙伴',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        trailing: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        onTap: loading ? null : onTap,
      ),
    );
  }
}
