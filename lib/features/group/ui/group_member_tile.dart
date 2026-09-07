import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_opacity.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/models/group_member_model.dart';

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
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    // 头像全栈级派生：暗色下走 onDeep@0.16 + onDeep（leading 容器同源），
    // light 保持 M3 规范 primaryContainer / onPrimaryContainer。
    final avatarBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.primaryContainer;
    final avatarFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : scheme.onPrimaryContainer;
    // 群主 chip CTA 全栈级派生：暗色下走 onDeep@0.16 + aurora.aurora
    // （与 DetectedModelCard「已加载」chip 同源），light 保持 M3 规范 primary。
    final ownerChipBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: AppOpacity.pressed)
        : scheme.primary.withValues(alpha: AppOpacity.pressed);
    final ownerChipFg = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;

    final roleLabel = member.isOwner ? '群主' : null;

    return NebulaListTile(
      leading: NebulaAvatar(
        radius: 22,
        glowOpacity: 0.3,
        glowBlur: 16,
        // 列表小头像光晕内收收敛（默认 -6），避免外扩漫出被 tile 裁成方块感；
        // hero 大头像才用 glowSpread: 0 让光晕真正外扩。
        initials: member.display.isNotEmpty && member.display != 'Unknown'
            ? member.display[0].toUpperCase()
            : null,
        backgroundColor: avatarBg,
        textStyle: TextStyle(
          color: avatarFg,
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
                color: ownerChipBg,
                borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
              ),
              child: Text(
                roleLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: ownerChipFg,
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
