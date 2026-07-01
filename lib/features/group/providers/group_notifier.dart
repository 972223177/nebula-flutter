import 'dart:async';

import '../../../core/services/grpc/cancel_token.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';
import '../../conversation/providers/conversation_list_provider.dart';
import '../../../core/services/push/push_event_dispatcher.dart';
import '../../../generated/nebula/conversation/conversation.pb.dart';
import '../data/models/group_model.dart';
import '../data/repositories/group_repository_provider.dart';

// ==========================================================================
// State
// ==========================================================================

sealed class GroupState {
  const GroupState();
}

class GroupInitial extends GroupState {
  const GroupInitial();
}

class GroupLoading extends GroupState {
  const GroupLoading();
}

class GroupLoaded extends GroupState {
  final GroupModel group;
  final List<GroupMemberModel> members;
  final int currentUserId;

  const GroupLoaded({
    required this.group,
    this.members = const [],
    this.currentUserId = 0,
  });
}

class GroupError extends GroupState {
  final String message;
  const GroupError({required this.message});
}

// ==========================================================================
// Notifier — SSOT 写法（Phase 3）
// ==========================================================================
class GroupNotifier extends Notifier<GroupState> {
  final List<StreamSubscription> _pushSubs = [];
  bool _disposed = false;

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  /// 从会话列表获取群名称（回退到 conversationId）。
  String _getConversationName(String groupId) {
    final convState = ref.read(conversationListProvider);
    if (convState is ConvListLoaded) {
      for (final c in convState.conversations) {
        if (c.conversationId == groupId) return c.displayName;
      }
    }
    return groupId;
  }

  @override
  GroupState build() {
    _disposed = false;

    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onGroupCreated.listen(_onGroupCreated));
    _pushSubs.add(dispatcher.onGroupInvited.listen(_onGroupInvited));
    _pushSubs.add(dispatcher.onGroupDissolved.listen(_onGroupDissolved));
    _pushSubs.add(dispatcher.onGroupUpdated.listen(_onGroupUpdated));
    _pushSubs.add(dispatcher.onMemberJoined.listen(_onMemberJoined));
    _pushSubs.add(dispatcher.onMemberLeft.listen(_onMemberLeft));
    _pushSubs.add(dispatcher.onMemberKicked.listen(_onMemberKicked));

    ref.onDispose(() {
      _disposed = true;
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    return const GroupInitial();
  }

  // ─── 操作方法 ───

  Future<CreateGroupResp?> createGroup(
      String name, List<int> memberUids) async {
    state = const GroupLoading();
    try {
      final repo = ref.read(groupRepositoryProvider);
      final resp = await repo.create(cancelToken: CancelToken(), name, memberUids);
      state = GroupLoaded(
        group: GroupModel.fromCreate(resp, int.parse(_userId)),
      );
      return resp;
    } catch (e) {
      if (!_disposed) state = GroupError(message: '$e');
      return null;
    }
  }

  Future<void> loadGroup(String groupId) async {
    state = const GroupLoading();
    try {
      final repo = ref.read(groupRepositoryProvider);
      final resp = await repo.groupMembers(cancelToken: CancelToken(), groupId);

      final currentState = state;
      final group = currentState is GroupLoaded
          ? currentState.group
          : GroupModel(
              groupId: groupId,
              name: _getConversationName(groupId),
              ownerUid: int.parse(_userId),
              createdAt: 0,
            );

      final members =
          resp.members.map((m) => GroupMemberModel.fromProto(m)).toList();

      state = GroupLoaded(
        group: group.copyWith(memberCount: members.length),
        members: members,
        currentUserId: int.parse(_userId),
      );
    } catch (e) {
      if (!_disposed) state = GroupError(message: '$e');
    }
  }

  Future<void> inviteMember(String groupId, List<int> uids) async {
    try {
      await ref.read(groupRepositoryProvider).invite(groupId, uids);
    } catch (e) {
      if (!_disposed) state = GroupError(message: '$e');
    }
  }

  Future<void> kickMember(String groupId, int uid) async {
    try {
      await ref.read(groupRepositoryProvider).kick(groupId, uid);
      _removeMember(uid);
    } catch (e) {
      if (!_disposed) state = GroupError(message: '$e');
    }
  }

  Future<void> leaveGroup(String groupId) async {
    try {
      await ref.read(groupRepositoryProvider).leave(groupId);
    } catch (e) {
      if (!_disposed) state = GroupError(message: '$e');
    }
  }

  Future<void> updateGroup(String groupId,
      {String? name, String? avatarUrl}) async {
    try {
      await ref
          .read(groupRepositoryProvider)
          .update(groupId, name: name, avatarUrl: avatarUrl);
      final current = state;
      if (current is GroupLoaded) {
        state = GroupLoaded(
          group: current.group.copyWith(name: name, avatarUrl: avatarUrl),
          members: current.members,
          currentUserId: current.currentUserId,
        );
      }
    } catch (e) {
      if (!_disposed) state = GroupError(message: '$e');
    }
  }

  // ─── Push 事件处理 ───

  void _onGroupCreated(GroupCreatedPayload payload) {
    final currentUserId = int.tryParse(_userId) ?? 0;
    state = GroupLoaded(
      group: GroupModel(
        groupId: payload.conversationId,
        name: payload.name,
        ownerUid: payload.creatorUid.toInt(),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
      currentUserId: currentUserId,
    );
  }

  void _onGroupInvited(GroupInvitedPayload payload) {
    // 被邀请入群：仅在当前未查看其他群时记录（避免覆盖正在查看的群信息）
    if (_disposed) return;
    final current = state;
    if (current is GroupLoaded) {
      // 已有群在展示→不覆盖，用户通过 conversation 列表进入邀请群
      return;
    }
    final currentUserId = int.tryParse(_userId) ?? 0;
    state = GroupLoaded(
      group: GroupModel(
        groupId: payload.conversationId,
        name: payload.name,
        ownerUid: payload.inviterUid.toInt(),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
      currentUserId: currentUserId,
    );
  }

  void _onGroupDissolved(GroupDissolvedPayload payload) {
    if (_disposed) return;
    final current = state;
    if (current is GroupLoaded && current.group.groupId == payload.conversationId) {
      state = const GroupInitial();
    }
  }

  void _onGroupUpdated(GroupUpdatedPayload payload) {
    final current = state;
    if (current is GroupLoaded &&
        current.group.groupId == payload.conversationId) {
      state = GroupLoaded(
        group: current.group.copyWith(
          name: payload.name.isNotEmpty ? payload.name : null,
          avatarUrl: payload.avatarUrl.isNotEmpty ? payload.avatarUrl : null,
        ),
        members: current.members,
        currentUserId: current.currentUserId,
      );
    }
  }

  /// MemberJoinedPayload 只有 uids 列表（无单成员详情），push 后重新拉取成员列表
  void _onMemberJoined(MemberJoinedPayload payload) {
    if (!_disposed) loadGroup(payload.conversationId);
  }

  void _onMemberLeft(MemberLeftPayload payload) {
    if (_disposed) return;
    _removeMember(payload.uid.toInt());
  }

  void _onMemberKicked(MemberKickedPayload payload) {
    if (_disposed) return;
    _removeMember(payload.uid.toInt());
  }

  void _removeMember(int uid) {
    final current = state;
    if (current is GroupLoaded) {
      state = GroupLoaded(
        group: current.group.copyWith(memberCount: current.members.length - 1),
        members: current.members.where((m) => m.uid != uid).toList(),
        currentUserId: current.currentUserId,
      );
    }
  }

  /// ReconnectCompensationService 兼容（Phase 1）
  void onMembersUpdated(String groupId, GroupMembersResp resp) {
    final members =
        resp.members.map((m) => GroupMemberModel.fromProto(m)).toList();
    final current = state;
    state = GroupLoaded(
      group: current is GroupLoaded
          ? current.group.copyWith(memberCount: members.length)
          : GroupModel(
              groupId: groupId, name: _getConversationName(groupId), ownerUid: 0, createdAt: 0),
      members: members,
      currentUserId: int.tryParse(_userId) ?? 0,
    );
  }
}

final groupNotifierProvider =
    NotifierProvider<GroupNotifier, GroupState>(GroupNotifier.new);
