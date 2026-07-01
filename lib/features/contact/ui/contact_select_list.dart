import 'package:flutter/material.dart';

import '../data/models/friend_model.dart';

/// 联系人选择列表 — 共享于抽屉列表 & 创建群聊。
///
/// 字母分组 + CircleAvatar + 可选 M3 Checkbox。
class ContactSelectList extends StatelessWidget {
  final Map<String, List<FriendModel>> groupedFriends;
  final Set<int> selectedUids;
  final ValueChanged<int>? onToggle;
  final void Function(FriendModel friend)? onTap;

  const ContactSelectList({
    super.key,
    required this.groupedFriends,
    this.selectedUids = const {},
    this.onToggle,
    this.onTap,
  });


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (groupedFriends.isEmpty) {
      return Center(
        child: Text(
          '暂无好友',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView(
      children: [
        for (final entry in groupedFriends.entries)
          _Section(
            letter: entry.key,
            friends: entry.value,
            selectedUids: selectedUids,
            onToggle: onToggle,
            onTap: onTap,
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String letter;
  final List<FriendModel> friends;
  final Set<int> selectedUids;
  final ValueChanged<int>? onToggle;
  final void Function(FriendModel friend)? onTap;

  const _Section({
    required this.letter,
    required this.friends,
    required this.selectedUids,
    this.onToggle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isSelectMode = onToggle != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 字母分组标题
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
          child: Text(
            letter,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final f in friends)
          ListTile(
            dense: true,
            leading: isSelectMode
                ? Checkbox(
                    value: selectedUids.contains(f.uid),
                    onChanged: (_) => onToggle?.call(f.uid),
                  )
                : CircleAvatar(
                    radius: 18,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text(
                      f.display.isNotEmpty ? f.display[0].toUpperCase() : '?',
                      style: TextStyle(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
            title: Text(
              f.display,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w500),
            ),
            onTap: () {
              if (isSelectMode) {
                onToggle?.call(f.uid);
              } else {
                onTap?.call(f);
              }
            },
          ),
      ],
    );
  }
}
