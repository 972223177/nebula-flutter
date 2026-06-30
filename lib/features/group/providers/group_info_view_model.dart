import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  GroupInfoPageReady copyWith({
    GroupModel? group,
    List<GroupMemberModel>? members,
    int? currentUserId,
    bool? isOwner,
    String? errorMessage,
    bool clearError = false,
  }) {
    return GroupInfoPageReady(
      group: group ?? this.group,
      members: members ?? this.members,
      currentUserId: currentUserId ?? this.currentUserId,
      isOwner: isOwner ?? this.isOwner,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

// ==========================================================================
// GroupInfoPageNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 内部 watch groupNotifierProvider（全局）→ 映射为页面 state。
// build() 在 GroupLoaded 时保留当前 errorMessage（防 Stream 覆盖）。
// 操作均委派给 groupNotifierProvider.notifier。
class GroupInfoPageNotifier extends Notifier<GroupInfoPageState> {
  @override
  GroupInfoPageState build() {
    final group = ref.watch(groupNotifierProvider);

    if (group is GroupLoaded) {
      final current = state;
      final currentUserId = group.currentUserId;
      return GroupInfoPageReady(
        group: group.group,
        members: group.members,
        currentUserId: currentUserId,
        isOwner: group.group.ownerUid == currentUserId,
        errorMessage:
            current is GroupInfoPageReady ? current.errorMessage : null,
      );
    }
    if (group is GroupError) return GroupInfoPageError(group.message);
    return const GroupInfoPageLoading();
  }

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
      _patchReady(errorMessage: '邀请成员失败: $e');
    }
  }

  /// 踢出成员。
  Future<void> kickMember(String groupId, int uid) async {
    try {
      await ref.read(groupNotifierProvider.notifier).kickMember(groupId, uid);
    } catch (e) {
      _patchReady(errorMessage: '踢出成员失败: $e');
    }
  }

  /// 退出群聊。
  Future<void> leaveGroup(String groupId) async {
    try {
      await ref.read(groupNotifierProvider.notifier).leaveGroup(groupId);
    } catch (e) {
      _patchReady(errorMessage: '退出群聊失败: $e');
    }
  }

  /// 更新群名称/头像。
  Future<void> updateGroup(String groupId, {String? name}) async {
    try {
      await ref
          .read(groupNotifierProvider.notifier)
          .updateGroup(groupId, name: name);
    } catch (e) {
      _patchReady(errorMessage: '更新群信息失败: $e');
    }
  }

  /// 消费一次性错误。
  void clearError() {
    _patchReady(clearError: true);
  }

  void _patchReady({
    String? errorMessage,
    bool clearError = false,
  }) {
    final current = state;
    if (current is! GroupInfoPageReady) return;
    state = current.copyWith(
      errorMessage: errorMessage,
      clearError: clearError,
    );
  }
}

final groupInfoViewModelProvider =
    NotifierProvider.autoDispose<GroupInfoPageNotifier, GroupInfoPageState>(
  GroupInfoPageNotifier.new,
);
