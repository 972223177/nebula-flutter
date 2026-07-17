import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/nebula_list_tile.dart';

/// 会话列表中的 AI 助手虚拟条目（固定第 1 条，M3 tonal 风格）。
class AiAssistantEntryTile extends StatelessWidget {
  final VoidCallback onTap;

  /// 是否处于准备/加载态：为 true 时禁用点击并展示进度指示，提示用户正在准备。
  final bool loading;

  /// 分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 分组末项（底部带圆角）。
  final bool isLastInGroup;

  const AiAssistantEntryTile({
    super.key,
    required this.onTap,
    this.loading = false,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      // 保留原 Card 的外边距（与列表其他元素对齐）。
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: NebulaListTile(
        isFirstInGroup: isFirstInGroup,
        isLastInGroup: isLastInGroup,
        leading: Container(
          // 极光渐变发光头像，与登录页品牌徽章呼应，强化暗色极光语言。
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: AppColors.auroraGradient,
            ),
            shape: BoxShape.circle,
            boxShadow: AppElevation.glow(
              AppColors.aurora,
              opacity: 0.4,
              blur: 16,
            ),
          ),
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
