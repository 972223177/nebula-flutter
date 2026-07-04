import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/cancel_token.dart';
import '../../../../core/services/local/database_provider.dart';
import '../../../../core/services/server_clock.dart';
import '../../../../generated/nebula/conversation/conversation.pb.dart';
import '../data/models/group_model.dart';
import 'group_state.dart';

/// [GroupNotifier] 的 push 事件处理模块。
///
/// 从 [GroupNotifier] 提取以减少主文件行数，负责 7 个 push 事件处理：
/// GROUP_CREATED / INVITED / DISSOLVED / UPDATED /
/// MEMBER_JOINED / LEFT / KICKED。
class GroupPushHandler {
  final Ref _ref;
  final String Function() _getUserId;
  final GroupState Function() _getState;
  final void Function(GroupState) _setState;
  final Future<void> Function(String, {CancelToken? cancelToken}) _loadGroup;

  GroupPushHandler({
    required Ref ref,
    required String Function() getUserId,
    required GroupState Function() getState,
    required void Function(GroupState) setState,
    required Future<void> Function(String, {CancelToken? cancelToken}) loadGroup,
  })  : _ref = ref,
        _getUserId = getUserId,
        _getState = getState,
        _setState = setState,
        _loadGroup = loadGroup;

  void onGroupCreated(GroupCreatedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    final currentUserId = int.tryParse(_getUserId()) ?? 0;
    _setState(GroupLoaded(
      group: GroupModel(
        groupId: payload.conversationId,
        name: payload.name,
        ownerUid: payload.creatorUid.toInt(),
        createdAt: serverClock.nowMs(),
      ),
      currentUserId: currentUserId,
    ));
  }

  void onGroupInvited(GroupInvitedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    final current = _getState();
    if (current is GroupLoaded) return; // 不覆盖正在查看的群
    final currentUserId = int.tryParse(_getUserId()) ?? 0;
    _setState(GroupLoaded(
      group: GroupModel(
        groupId: payload.conversationId,
        name: payload.name,
        ownerUid: payload.inviterUid.toInt(),
        createdAt: serverClock.nowMs(),
      ),
      currentUserId: currentUserId,
    ));
  }

  void onGroupDissolved(GroupDissolvedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    final current = _getState();
    if (current is GroupLoaded &&
        current.group.groupId == payload.conversationId) {
      _ref
          .read(groupMembersDaoProvider)
          .deleteByGroup(payload.conversationId);
      _setState(const GroupInitial());
    }
  }

  Future<void> onGroupUpdated(GroupUpdatedPayload payload) async {
    final current = _getState();
    if (current is GroupLoaded &&
        current.group.groupId == payload.conversationId) {
      _setState(GroupLoaded(
        group: current.group.copyWith(
          name: payload.name.isNotEmpty ? payload.name : null,
          avatarUrl: payload.avatarUrl.isNotEmpty ? payload.avatarUrl : null,
        ),
        currentUserId: current.currentUserId,
      ));
    }

    final dao = _ref.read(conversationsDaoProvider);
    await dao.updateGroupMetadata(
      conversationId: payload.conversationId,
      name: payload.name,
      avatarUrl: payload.avatarUrl,
    );
  }

  void onMemberJoined(MemberJoinedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    _loadGroup(payload.conversationId, cancelToken: token);
  }

  void onMemberLeft(MemberLeftPayload payload) {
    _ref.read(groupMembersDaoProvider).deleteByGroupAndUid(
          payload.conversationId,
          payload.uid.toInt(),
        );
  }

  void onMemberKicked(MemberKickedPayload payload) {
    _ref.read(groupMembersDaoProvider).deleteByGroupAndUid(
          payload.conversationId,
          payload.uid.toInt(),
        );
  }
}
