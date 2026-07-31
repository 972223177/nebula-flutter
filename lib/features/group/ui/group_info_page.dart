import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_refreshable.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/operation_spinner.dart';
import 'package:nebula_flutter/core/widgets/refresh_button.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/group/providers/group_info_view_model.dart';
import 'package:nebula_flutter/features/group/ui/group_info_content.dart';
import 'package:nebula_flutter/features/group/ui/user_search_delegate.dart';

/// 群信息页（纯 UI）。
///
/// 数据 + 操作全部走 groupInfoViewModelProvider。
/// initState 中触发首次加载（防 rebuild 重复调用）。
class GroupInfoPage extends ConsumerStatefulWidget {
  final String groupId;
  // 是否从群聊页进入本页。用于「进入群聊」按钮：从群聊进入时直接 pop 回原
  // 群聊实例，避免栈上叠出第二个群聊页；从群列表/搜索进入时则 pushReplacement。
  final bool fromChat;

  const GroupInfoPage({
    super.key,
    required this.groupId,
    this.fromChat = false,
  });

  @override
  ConsumerState<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends ConsumerState<GroupInfoPage> {
  static const _log = NebulaLogger('GroupInfoPage');

  @override
  void initState() {
    super.initState();
    // 进入页面一次性加载群信息。
    // 必须延后到首帧 build 完成后执行：loadGroup 链路会同步修改
    // groupNotifierProvider 的 state（置 GroupLoading），在 initState/build
    // 期间直接修改 provider 会触发 Riverpod 的
    // "Tried to modify a provider while the widget tree was building" 异常。
    // 用 addPostFrameCallback 延后到首帧绘制后，避开 build 阶段。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(groupInfoViewModelProvider.notifier).loadGroup(widget.groupId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(groupInfoViewModelProvider);
    final vm = ref.read(groupInfoViewModelProvider.notifier);
    final theme = Theme.of(context);

    // 副作用：errorMessage 变化时弹 SnackBar + 消费（重复相同值不触发）
    ref.listen<GroupInfoPageState>(groupInfoViewModelProvider, (prev, next) {
      if (next is GroupInfoPageReady && next.errorMessage != null) {
        final prevError = prev is GroupInfoPageReady ? prev.errorMessage : null;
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
      } catch (e) {
        _log.debug('刷新群信息失败: $e');
        return false;
      }
    }

    // 统一 Scaffold/AppBar：所有状态共享一个 AppBar，避免嵌套 Scaffold 双重 AppBar。
    late final List<Widget> actions;
    late final Widget body;
    switch (state) {
      case GroupInfoPageLoading():
        actions = const [];
        body = const ShimmerGroupInfo();
      case GroupInfoPageError(:final message):
        actions = const [];
        body = EmptyState(
          icon: Icons.error_outline,
          message: '加载失败: $message',
          onRetry: onRefresh,
        );
      case GroupInfoPageReady(
        :final group,
        :final members,
        :final isOwner,
        :final currentUserId,
        :final operatingMessage,
      ):
        actions = [
          if (NebulaRefreshable.isDesktop)
            RefreshButton(onRefresh: onRefresh),
          if (isOwner)
            IconButton(
              icon: OperationSpinner(
                isLoading: operatingMessage != null,
                child: const Icon(Icons.edit),
              ),
              onPressed: operatingMessage != null
                  ? null
                  : () =>
                        _editGroupName(context, group.name, widget.groupId, vm),
            ),
        ];
        body = GroupInfoContent(
          group: group,
          members: members,
          isOwner: isOwner,
          currentUserId: currentUserId,
          isOperating: operatingMessage != null,
          operatingMessage: operatingMessage,
          vm: vm,
          theme: theme,
          onRefresh: onRefresh,
          onInviteMembers: () => _inviteMembers(context, widget.groupId, vm),
          onEditName: (name) =>
              _editGroupName(context, name, widget.groupId, vm),
          onKick: (uid, name) =>
              _confirmKick(context, uid, name, widget.groupId, vm),
          onLeave: (name) => _confirmLeave(context, name, widget.groupId, vm),
          // 进入群聊：从群聊页进入（fromChat）时直接 pop 回原群聊实例，
          // 避免栈上叠出第二个群聊页；否则（从群列表/搜索进入）push 群聊页，
          // 保留群信息页在返回栈中，使返回路径为「群聊 → 群信息 → 群列表」。
          onEnterChat: () {
            if (widget.fromChat) {
              context.pop();
            } else {
              context.push(
                '${RoutePaths.conversations}/${widget.groupId}',
              );
            }
          },
        );
      case GroupInfoPageOperating():
        // 实际由 Ready.operatingMessage 承载，此分支作为降级占位。
        actions = const [];
        body = const ShimmerGroupInfo();
    }

    return NebulaScaffold(
      appBar: AppBar(title: const Text('群信息'), actions: actions),
      body: body,
    );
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
    vm.inviteMember(groupId, uids.toList());
  }
}

Future<void> _editGroupName(
  BuildContext context,
  String currentName,
  String groupId,
  GroupInfoPageNotifier vm,
) async {
  final name = await NebulaDialog.input(
    context,
    title: '编辑群名称',
    initial: currentName,
    hint: '请输入新群名称',
    labelText: '群名称',
  );
  if (name != null && name.trim().isNotEmpty) {
    vm.updateGroup(groupId, name: name.trim());
  }
}

Future<void> _confirmKick(
  BuildContext context,
  int uid,
  String name,
  String groupId,
  GroupInfoPageNotifier vm,
) async {
  final ok = await NebulaDialog.destructive(
    context,
    title: '踢出成员',
    message: '确定要踢出 $name 吗？',
    confirmText: '踢出',
  );
  if (ok) vm.kickMember(groupId, uid);
}

Future<void> _confirmLeave(
  BuildContext context,
  String name,
  String groupId,
  GroupInfoPageNotifier vm,
) async {
  final ok = await NebulaDialog.destructive(
    context,
    title: '退出群聊',
    message: '确定要退出「$name」吗？',
    confirmText: '退出',
  );
  if (ok) {
    vm.leaveGroup(groupId);
    if (context.mounted) context.pop();
  }
}
