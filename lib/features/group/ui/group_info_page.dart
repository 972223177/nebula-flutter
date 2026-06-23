import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/top_notification.dart';
import '../providers/group_notifier.dart';
import 'group_member_tile.dart';
import 'user_search_delegate.dart';

/// 群信息页（Phase 3）。
///
/// 展示群信息 + 成员列表 + 操作入口（邀请/退出/编辑/踢人）。
class GroupInfoPage extends ConsumerStatefulWidget {
  final String groupId;

  const GroupInfoPage({super.key, required this.groupId});

  @override
  ConsumerState<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends ConsumerState<GroupInfoPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(groupNotifierProvider.notifier).loadGroup(widget.groupId);
    });
  }

  Future<void> _inviteMembers() async {
    final uids = await showSearch<Set<int>>(
      context: context,
      delegate: UserSearchDelegate(),
    );
    if (uids != null && uids.isNotEmpty && mounted) {
      await ref
          .read(groupNotifierProvider.notifier)
          .inviteMember(widget.groupId, uids.toList());
      if (mounted) ref.read(groupNotifierProvider.notifier).loadGroup(widget.groupId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(groupNotifierProvider);
    final theme = Theme.of(context);

    ref.listen(groupNotifierProvider, (prev, next) {
      if (next is GroupError && prev is! GroupError) {
        TopNotification.showError(context, next.message);
      }
    });

    if (state is GroupLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('群信息')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (state is GroupError) {
      return Scaffold(
        appBar: AppBar(title: const Text('群信息')),
        body: Center(child: Text('加载失败: ${state.message}')),
      );
    }

    if (state is! GroupLoaded) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final loaded = state;
    final isOwner = loaded.group.ownerUid == loaded.currentUserId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('群信息'),
        actions: [
          if (isOwner)
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => _editGroupName(loaded.group.name),
            ),
        ],
      ),
      body: ListView(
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
                    loaded.group.name.isNotEmpty
                        ? loaded.group.name[0].toUpperCase()
                        : '?',
                    style: theme.textTheme.headlineMedium,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  loaded.group.name,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${loaded.group.memberCount} 位成员',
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
            itemCount: loaded.members.length,
            itemBuilder: (context, index) {
              final m = loaded.members[index];
              return GroupMemberTile(
                member: m,
                isCurrentUser: m.uid == loaded.currentUserId,
                onKick: isOwner && m.uid != loaded.currentUserId
                    ? () => _confirmKick(m.uid, m.display)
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
                  child: OutlinedButton.icon(
                    onPressed: _inviteMembers,
                    icon: const Icon(Icons.person_add),
                    label: const Text('邀请好友'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmLeave(loaded.group.name),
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
    );
  }

  void _editGroupName(String currentName) {
    final controller = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑群名称'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: '新群名称'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref
                  .read(groupNotifierProvider.notifier)
                  .updateGroup(widget.groupId, name: controller.text.trim());
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _confirmKick(int uid, String name) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('踢出成员'),
        content: Text('确定要踢出 $name 吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(groupNotifierProvider.notifier).kickMember(widget.groupId, uid);
            },
            child: Text('踢出', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ],
      ),
    );
  }

  void _confirmLeave(String groupName) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出群聊'),
        content: Text('确定要退出「$groupName」吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(groupNotifierProvider.notifier).leaveGroup(widget.groupId);
              if (mounted) context.pop();
            },
            child: Text('退出', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ],
      ),
    );
  }
}
