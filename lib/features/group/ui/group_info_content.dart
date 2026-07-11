import 'package:flutter/material.dart';

import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/operation_spinner.dart';
import '../../../../core/widgets/refresh_button.dart';
import '../../../../core/widgets/refreshable_list_view.dart';
import '../data/models/group_model.dart';
import '../providers/group_info_view_model.dart';
import 'group_member_tile.dart';

/// 群信息页面主体内容 Widget。
///
/// 包含群基本信息头像/名称/人数、成员列表、操作按钮（邀请/踢出/退出）。
/// 从 [GroupInfoPage] 中提取以减少主文件行数。
class GroupInfoContent extends StatelessWidget {
  final GroupModel group;
  final List<GroupMemberModel> members;
  final bool isOwner;
  final int currentUserId;
  final bool isOperating;
  final String? operatingMessage;
  final GroupInfoPageNotifier vm;
  final ThemeData theme;
  final Future<bool> Function() onRefresh;
  final VoidCallback onInviteMembers;
  final void Function(String) onEditName;
  final void Function(int, String) onKick;
  final void Function(String) onLeave;
  final VoidCallback onEnterChat;

  const GroupInfoContent({
    super.key,
    required this.group,
    required this.members,
    required this.isOwner,
    required this.currentUserId,
    this.isOperating = false,
    this.operatingMessage,
    required this.vm,
    required this.theme,
    required this.onRefresh,
    required this.onInviteMembers,
    required this.onEditName,
    required this.onKick,
    required this.onLeave,
    required this.onEnterChat,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('群信息'),
        actions: [
          if (AppRefreshIndicator.isDesktop)
            RefreshButton(onRefresh: onRefresh),
          if (isOwner)
            IconButton(
              icon: OperationSpinner(
                isLoading: isOperating,
                child: const Icon(Icons.edit),
              ),
              onPressed: isOperating ? null : () => onEditName(group.name),
            ),
        ],
      ),
      body: RefreshableListView(
        showDesktopButton: false, // AppBar 已有刷新按钮
        onRefresh: onRefresh,
        isEmpty: false,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            // 群基本信息
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text(
                      group.name.isNotEmpty
                          ? group.name[0].toUpperCase()
                          : '?',
                      style: theme.textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(group.name, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    '${group.memberCount} 位成员',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            // 成员列表标题
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                '群成员',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            // 成员列表
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: members.length,
              itemBuilder: (context, index) {
                final m = members[index];
                return GroupMemberTile(
                  member: m,
                  isCurrentUser: m.uid == currentUserId,
                  onKick: isOwner && m.uid != currentUserId && !isOperating
                      ? () => onKick(m.uid, m.display)
                      : null,
                );
              },
            ),
            const Divider(),
            // 操作按钮
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      // 进行中(踢人/邀请/退出)禁用，避免 pop 触发 Notifier dispose 取消进行中的操作。
                      onPressed: isOperating ? null : onEnterChat,
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('进入群聊'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: isOperating ? null : onInviteMembers,
                      icon: const Icon(Icons.person_add),
                      label: const Text('邀请好友'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: isOperating ? null : () => onLeave(group.name),
                      icon: Icon(Icons.exit_to_app,
                          color: theme.colorScheme.error),
                      label: Text(
                        '退出群聊',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
