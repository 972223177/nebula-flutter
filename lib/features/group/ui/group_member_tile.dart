import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_icon_size.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_list_tile.dart';
import '../data/models/group_model.dart';

/// 群成员条目组件。
class GroupMemberTile extends StatelessWidget {
  final GroupMemberModel member;
  final bool isCurrentUser;
  final VoidCallback? onKick;

  /// 分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 分组末项（底部带圆角）。
  final bool isLastInGroup;

  /// 软分组底色（plan 极光主题 C）。与 [NebulaListTile.groupColor] 同源。
  final Color? groupColor;

  const GroupMemberTile({
    super.key,
    required this.member,
    this.isCurrentUser = false,
    this.onKick,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
    this.groupColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final roleLabel = member.isOwner ? '群主' : null;

    return NebulaListTile(
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      groupColor: groupColor,
      leading: Container(
        // 暗色极光：群成员头像外裹品牌主色微光，与好友/会话头像统一。
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: AppElevation.glow(
            scheme.primary,
            opacity: 0.3,
            blur: 16,
            spread: 0,
          ),
        ),
        child: CircleAvatar(
          radius: 22,
          backgroundColor: scheme.primaryContainer,
          child: Text(
            member.display.isNotEmpty && member.display != 'Unknown'
                ? member.display[0].toUpperCase()
                : '?',
            style: TextStyle(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              member.display,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (isCurrentUser) ...[
            const SizedBox(width: 6),
            Text(
              '(我)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (roleLabel != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: AppOpacity.pressed),
                borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
              ),
              child: Text(
                roleLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
      trailing: onKick != null
          ? IconButton(
              icon: const Icon(Icons.person_remove_outlined, size: AppIconSize.sm),
              color: AppColors.danger,
              tooltip: '踢出',
              onPressed: onKick,
            )
          : null,
      onLongPress: onKick,
    );
  }
}
