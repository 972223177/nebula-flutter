import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/cancel_scope.dart';
import '../data/models/group_model.dart';
import '../providers/group_notifier.dart';

// ==========================================================================
// 群信息页状态
// ==========================================================================

sealed class GroupInfoPageState {
  const GroupInfoPageState();
}

class GroupInfoPageLoading extends GroupInfoPageState {
  const GroupInfoPageLoading();
}

class GroupInfoPageError extends GroupInfoPageState {
  final String message;
  const GroupInfoPageError(this.message);
}

class GroupInfoPageReady extends GroupInfoPageState {
  final GroupModel group;
  final List<GroupMemberModel> members;
  final int currentUserId;
  final bool isOwner;
  final String? errorMessage;

  const GroupInfoPageReady({
    required this.group,
    required this.members,
    required this.currentUserId,
    required this.isOwner,
    this.errorMessage,
  });
}

// ==========================================================================
// GroupInfoPageNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// _errorMessage 用实例字段保存：build() 首次执行时不可读 state，
// 实例字段直接读取不触发 self-read。
// Stream 推送时 build() 重入，自动携带当前 _errorMessage。
class GroupInfoPageNotifier extends Notifier<GroupInfoPageState> with CancelScope<GroupInfoPageState> {
  String? _errorMessage;

  @override
  GroupInfoPageState scopedBuild() {
    final group = ref.watch(groupNotifierProvider);

    if (group is GroupLoaded) {
      final currentUserId = group.currentUserId;
      return GroupInfoPageReady(
        group: group.group,
        members: group.members,
        currentUserId: currentUserId,
        isOwner: group.group.ownerUid == currentUserId,
        errorMessage: _errorMessage,
      );
    }
    if (group is GroupError) return GroupInfoPageError(group.message);
    return const GroupInfoPageLoading();
  }

  // ─── 操作方法（委派给 groupNotifierProvider.notifier）───

  /// 加载群信息（进入页面时调用）。
  Future<void> loadGroup(String groupId) async {
    await ref.read(groupNotifierProvider.notifier).loadGroup(groupId);
  }

  /// 邀请成员。
  Future<void> inviteMember(String groupId, List<int> uids) async {
    try {
      await ref
          .read(groupNotifierProvider.notifier)
          .inviteMember(groupId, uids);
      await ref.read(groupNotifierProvider.notifier).loadGroup(groupId);
    } catch (e) {
      _patchError('邀请成员失败: $e');
    }
  }

  /// 踢出成员。
  Future<void> kickMember(String groupId, int uid) async {
    try {
      await ref.read(groupNotifierProvider.notifier).kickMember(groupId, uid);
    } catch (e) {
      _patchError('踢出成员失败: $e');
    }
  }

  /// 退出群聊。
  Future<void> leaveGroup(String groupId) async {
    try {
      await ref.read(groupNotifierProvider.notifier).leaveGroup(groupId);
    } catch (e) {
      _patchError('退出群聊失败: $e');
    }
  }

  /// 更新群名称/头像。
  Future<void> updateGroup(String groupId, {String? name}) async {
    try {
      await ref
          .read(groupNotifierProvider.notifier)
          .updateGroup(groupId, name: name);
    } catch (e) {
      _patchError('更新群信息失败: $e');
    }
  }

  /// 消费一次性错误。
  void clearError() {
    _errorMessage = null;
    _emit();
  }

  void _patchError(String message) {
    _errorMessage = message;
    _emit();
  }

  void _emit() {
    final group = ref.read(groupNotifierProvider);
    if (group is GroupLoaded) {
      state = GroupInfoPageReady(
        group: group.group,
        members: group.members,
        currentUserId: group.currentUserId,
        isOwner: group.group.ownerUid == group.currentUserId,
        errorMessage: _errorMessage,
      );
    }
  }
}

final groupInfoViewModelProvider =
    NotifierProvider.autoDispose<GroupInfoPageNotifier, GroupInfoPageState>(
  GroupInfoPageNotifier.new,
);
