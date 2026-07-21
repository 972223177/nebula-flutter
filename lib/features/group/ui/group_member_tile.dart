import 'package:flutter/material.dart';

import '../../../core/theme/app_icon_size.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/aurora_colors.dart';
import '../../../core/widgets/nebula_avatar.dart';
import '../../../core/widgets/nebula_list_tile.dart';
import '../data/models/group_model.dart';

/// 群成员条目组件。
class GroupMemberTile extends StatelessWidget {
  final GroupMemberModel member;
  final bool isCurrentUser;
  final VoidCallback? onKick;

  const GroupMemberTile({
    super.key,
    required this.member,
    this.isCurrentUser = false,
    this.onKick,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = Theme.of(context).extension<AuroraColors>();

    final roleLabel = member.isOwner ? '群主' : null;

    return NebulaListTile(
      leading: NebulaAvatar(
        radius: 22,
        glowOpacity: 0.3,
        glowBlur: 16,
        glowSpread: 0,
        initials: member.display.isNotEmpty && member.display != 'Unknown'
            ? member.display[0].toUpperCase()
            : '?',
        textStyle: TextStyle(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
              color: auroraColors!.danger,
              tooltip: '踢出',
              onPressed: onKick,
            )
          : null,
      titleTooltip: member.display,
      onLongPress: onKick,
    );
  }
}
