import 'package:flutter/material.dart';

import '../data/models/group_model.dart';

/// 群成员条目组件（Phase 3）。
///
/// 头像 + 用户名 + 角色标签（群主/管理员/成员）。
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

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Text(
          member.display.isNotEmpty ? member.display[0].toUpperCase() : '?',
        ),
      ),
      title: Row(
        children: [
          Flexible(child: Text(member.display)),
          if (member.isOwner) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withAlpha(30),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '群主',
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: isCurrentUser ? const Text('我') : null,
      onLongPress: onKick,
    );
  }
}
