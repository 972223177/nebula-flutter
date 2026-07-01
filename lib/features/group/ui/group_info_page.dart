import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/app_refresh_indicator.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/refresh_button.dart';
import '../../../../core/widgets/refreshable_list_view.dart';
import '../../../../core/widgets/shimmer_list.dart';
import '../../../../core/widgets/top_notification.dart';
import '../data/models/group_model.dart';
import '../providers/group_info_view_model.dart';
import 'group_member_tile.dart';
import 'user_search_delegate.dart';

/// 群信息页（纯 UI）。
///
/// 数据 + 操作全部走 groupInfoViewModelProvider。
/// initState 中触发首次加载（防 rebuild 重复调用）。
class GroupInfoPage extends ConsumerStatefulWidget {
  final String groupId;

  const GroupInfoPage({super.key, required this.groupId});

  @override
  ConsumerState<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends ConsumerState<GroupInfoPage> {
  bool _loaded = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(groupInfoViewModelProvider);
    final vm = ref.read(groupInfoViewModelProvider.notifier);
    final theme = Theme.of(context);

    // 首次加载（仅一次）
    if (!_loaded) {
      _loaded = true;
      Future.microtask(() => vm.loadGroup(widget.groupId));
    }

    // 副作用：errorMessage 变化时弹 SnackBar + 消费（重复相同值不触发）
    ref.listen<GroupInfoPageState>(groupInfoViewModelProvider, (prev, next) {
      if (next is GroupInfoPageReady && next.errorMessage != null) {
        final prevError =
            prev is GroupInfoPageReady ? prev.errorMessage : null;
        if (next.errorMessage != prevError) {
          TopNotification.showErrorCtx(context, next.errorMessage!);
          vm.clearError();
        }
      }
    });

    Future<bool> onRefresh() async {
      try {
        await vm.loadGroup(widget.groupId);
        final s = ref.read(groupInfoViewModelProvider);
        return s is! GroupInfoPageError;
      } catch (_) {
        return false;
      }
    }

    return switch (state) {
      GroupInfoPageLoading() => Scaffold(
          appBar: AppBar(title: const Text('群信息')),
          body: const ShimmerGroupInfo(),
        ),
      GroupInfoPageError(:final message) => Scaffold(
          appBar: AppBar(title: const Text('群信息')),
          body: EmptyState(
            icon: Icons.error_outline,
            message: '加载失败: $message',
            onRetry: onRefresh,
          ),
        ),
      GroupInfoPageReady(
        :final group,
        :final members,
        :final isOwner,
        :final currentUserId,
      ) =>
        _GroupInfoContent(
          group: group,
          members: members,
          isOwner: isOwner,
          currentUserId: currentUserId,
          vm: vm,
          theme: theme,
          onRefresh: onRefresh,
          onInviteMembers: () =>
              _inviteMembers(context, widget.groupId, vm),
          onEditName: (name) =>
              _editGroupName(context, name, widget.groupId, vm),
          onKick: (uid, name) =>
              _confirmKick(context, uid, name, widget.groupId, vm),
          onLeave: (name) =>
              _confirmLeave(context, name, widget.groupId, vm),
        ),
    };
  }
}

// ─── 操作入口（需要 BuildContext 弹 dialog + 导航，保留在 Widget 层） ───

Future<void> _inviteMembers(
  BuildContext context,
  String groupId,
  GroupInfoPageNotifier vm,
) async {
  final uids = await showSearch<Set<int>>(
    context: context,
    delegate: UserSearchDelegate(),
  );
  if (uids != null && uids.isNotEmpty && context.mounted) {
    await vm.inviteMember(groupId, uids.toList());
  }
}

void _editGroupName(
  BuildContext context,
  String currentName,
  String groupId,
  GroupInfoPageNotifier vm,
) {
  final controller = TextEditingController(text: currentName);
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('编辑群名称'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '群名称',
          hintText: '请输入新群名称',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            vm.updateGroup(groupId, name: controller.text.trim());
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

void _confirmKick(
  BuildContext context,
  int uid,
  String name,
  String groupId,
  GroupInfoPageNotifier vm,
) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('踢出成员'),
      content: Text('确定要踢出 $name 吗？'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            vm.kickMember(groupId, uid);
          },
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: const Text('踢出'),
        ),
      ],
    ),
  );
}

void _confirmLeave(
  BuildContext context,
  String name,
  String groupId,
  GroupInfoPageNotifier vm,
) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('退出群聊'),
      content: Text('确定要退出「$name」吗？'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            vm.leaveGroup(groupId);
            if (context.mounted) context.pop();
          },
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: const Text('退出'),
        ),
      ],
    ),
  );
}

// ─── 内容 Widget ───

class _GroupInfoContent extends StatelessWidget {
  final GroupModel group;
  final List<GroupMemberModel> members;
  final bool isOwner;
  final int currentUserId;
  final GroupInfoPageNotifier vm;
  final ThemeData theme;
  final Future<bool> Function() onRefresh;
  final VoidCallback onInviteMembers;
  final void Function(String) onEditName;
  final void Function(int, String) onKick;
  final void Function(String) onLeave;

  const _GroupInfoContent({
    required this.group,
    required this.members,
    required this.isOwner,
    required this.currentUserId,
    required this.vm,
    required this.theme,
    required this.onRefresh,
    required this.onInviteMembers,
    required this.onEditName,
    required this.onKick,
    required this.onLeave,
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
              icon: const Icon(Icons.edit),
              onPressed: () => onEditName(group.name),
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
                  onKick: isOwner && m.uid != currentUserId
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
                    child: OutlinedButton.icon(
                      onPressed: onInviteMembers,
                      icon: const Icon(Icons.person_add),
                      label: const Text('邀请好友'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => onLeave(group.name),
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
