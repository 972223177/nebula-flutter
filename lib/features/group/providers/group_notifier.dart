import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';
import '../../../core/services/grpc/cancel_scope.dart';
import '../../../core/services/grpc/cancel_token.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/services/push/push_event_dispatcher.dart';
import '../../../core/services/server_clock.dart';
import '../../../generated/nebula/conversation/conversation.pb.dart';
import '../../profile/data/models/user_info_model.dart';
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
//
// 业务方法接收外部 cancelToken：调用方(GroupInfoPageNotifier / CreateGroupPageNotifier
// 等 autoDispose)离开页面 → token.cancel() → 全局 Notifier 中途挂起的请求一并取消。
class GroupNotifier extends Notifier<GroupState> with CancelScope<GroupState> {
  final List<StreamSubscription> _pushSubs = [];

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  /// 从 conversations 表获取群名称(回退到 groupId)。
  ///
  /// 之前用 `ref.read(conversationListProvider)` 拿内存数据,违反 SSOT
  /// (跨 Notifier 读业务数据 + 内存副本与 db 不一致风险)。
  /// 改用 [ConversationsDao.findById] 直接查 db,数据源唯一。
  Future<String> _getConversationName(String groupId) async {
    final dao = ref.read(conversationsDaoProvider);
    final conv = await dao.findById(groupId);
    return conv?.displayName ?? groupId;
  }

  @override
  GroupState scopedBuild() {
    final token = cancelToken; // 闭包捕获本轮 build 的 token

    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onGroupCreated.listen((p) => _onGroupCreated(p, token)));
    _pushSubs.add(dispatcher.onGroupInvited.listen((p) => _onGroupInvited(p, token)));
    _pushSubs.add(dispatcher.onGroupDissolved.listen(_onGroupDissolved));
    _pushSubs.add(dispatcher.onGroupUpdated.listen(_onGroupUpdated));
    _pushSubs.add(dispatcher.onMemberJoined.listen((p) => _onMemberJoined(p, token)));
    _pushSubs.add(dispatcher.onMemberLeft.listen(_onMemberLeft));
    _pushSubs.add(dispatcher.onMemberKicked.listen(_onMemberKicked));

    ref.onDispose(() {
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    return const GroupInitial();
  }

  // ─── 操作方法 ───

  Future<CreateGroupResp?> createGroup(
      String name, List<int> memberUids, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    state = const GroupLoading();
    try {
      final repo = ref.read(groupRepositoryProvider);
      final resp = await repo.create(cancelToken: token, name, memberUids);
      if (token.isCancelled) return null;
      state = GroupLoaded(
        group: GroupModel.fromCreate(resp, int.parse(_userId)),
      );
      return resp;
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
      return null;
    }
  }

  Future<void> loadGroup(String groupId, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    state = const GroupLoading();
    try {
      final repo = ref.read(groupRepositoryProvider);
      final resp = await repo.groupMembers(cancelToken: token, groupId);
      if (token.isCancelled) return;

      final currentState = state;
      final group = currentState is GroupLoaded
          ? currentState.group
          : GroupModel(
              groupId: groupId,
              name: await _getConversationName(groupId),
              ownerUid: int.parse(_userId),
              createdAt: 0,
            );

      final members =
          resp.members.map((m) => GroupMemberModel.fromProto(m)).toList();

      // 惰性更新 user_info 表:群成员列表拉回后,批量把每个成员的
      // displayName/avatarUrl/username 写本地 db,后续 chat/contact
      // 路径查"对方名字"时(走 [UserInfoDao.findByUid])直接命中。
      // 触发点:进入群信息页时一次性更新,避免后续零散拉取。
      //
      // **写入策略(Phase 6 轻量 SSOT)**:
      // - 后端 `conversation/group_members` 直查 DB 拉取,**保证最新**
      // - 因此用 `upsert`(覆盖语义)写入 user_info,本地不保留过期值
      // - 这样 user_info 表是"全平台成员元数据缓存",跨群/私聊/好友页一致
      //   都从 user_info 拿,而 user_info 由群 pull 持续刷新
      if (members.isNotEmpty) {
        final userInfoDao = ref.read(userInfoDaoProvider);
        for (final m in members) {
          await userInfoDao.upsert(UserInfoModel(
            uid: m.uid,
            username: m.username,
            displayName: m.displayName,
            avatarUrl: m.avatarUrl,
            updatedAt: serverClock.nowMs(),
          ));
        }
      }

      // Phase 6 轻量 SSOT:用 user_info 表的 displayName/avatarUrl 丰富成员。
      // 由于 user_info 已被群 pull 写入(覆盖式),enrich 等价于"用同
      // 一份数据再走一遍 user_info 读出"。意义在于:
      // - 未来 user_info 由其他路径(私聊消息中提到某人等)更新时,
      //   enrich 自动取到那个更新版的元数据,无需在此处再写逻辑
      // - 保持"群成员走 user_info"的统一抽象,Phase 7+ 切到 group_members
      //   表时,enrich 接口签名不变
      final enrichedMembers = await enrichMembersWithUserInfo(
        members,
        (uid) => ref.read(userInfoDaoProvider).findByUid(uid),
      );

      state = GroupLoaded(
        group: group.copyWith(memberCount: enrichedMembers.length),
        members: enrichedMembers,
        currentUserId: int.parse(_userId),
      );
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> inviteMember(String groupId, List<int> uids, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref.read(groupRepositoryProvider).invite(groupId, uids, cancelToken: token);
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> kickMember(String groupId, int uid, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref.read(groupRepositoryProvider).kick(groupId, uid, cancelToken: token);
      if (token.isCancelled) return;
      _removeMember(uid);
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> leaveGroup(String groupId, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref.read(groupRepositoryProvider).leave(groupId, cancelToken: token);
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> updateGroup(String groupId,
      {String? name, String? avatarUrl, CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref
          .read(groupRepositoryProvider)
          .update(groupId, name: name, avatarUrl: avatarUrl, cancelToken: token);
      if (token.isCancelled) return;
      final current = state;
      if (current is GroupLoaded) {
        state = GroupLoaded(
          group: current.group.copyWith(name: name, avatarUrl: avatarUrl),
          members: current.members,
          currentUserId: current.currentUserId,
        );
      }
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  // ─── Push 事件处理 ───

  void _onGroupCreated(GroupCreatedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    final currentUserId = int.tryParse(_userId) ?? 0;
    state = GroupLoaded(
      group: GroupModel(
        groupId: payload.conversationId,
        name: payload.name,
        ownerUid: payload.creatorUid.toInt(),
        createdAt: serverClock.nowMs(),
      ),
      currentUserId: currentUserId,
    );
  }

  void _onGroupInvited(GroupInvitedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    // 被邀请入群：仅在当前未查看其他群时记录（避免覆盖正在查看的群信息）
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
        createdAt: serverClock.nowMs(),
      ),
      currentUserId: currentUserId,
    );
  }

  void _onGroupDissolved(GroupDissolvedPayload payload) {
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
  void _onMemberJoined(MemberJoinedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    loadGroup(payload.conversationId, cancelToken: token);
  }

  void _onMemberLeft(MemberLeftPayload payload) {
    _removeMember(payload.uid.toInt());
  }

  void _onMemberKicked(MemberKickedPayload payload) {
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
  ///
  /// 同步签名是为了与 ReconnectCompensationService 的 fire-and-forget
  /// 回调兼容(原 `void` 签名),改 async 会导致 ref disposed 后访问 _userId
  /// 抛 StateError。name 在没有 cache 时用 groupId 兜底,接受"显示稍
  /// 差一点"的妥协 —— 用户在群信息页主动 reload 时会走 [loadGroup] 重新
  /// 查 db 拿到正确名字。
  ///
  /// **注意**:重连补偿路径不调用 `enrichMembersWithUserInfo`,原因:
  /// 1. 同步签名限制(async 会导致 ref disposed 后访问 _userId 抛 StateError)
  /// 2. 重连补偿发生在用户未打开群信息页时,UI 不消费 state 成员
  /// 3. user_info 表已在 `loadGroup` 路径中惰性 upsert,数据最终一致
  ///    下次用户进入群信息页 reload 时会走 [loadGroup] 完成 enrich
  void onMembersUpdated(String groupId, GroupMembersResp resp) {
    final members =
        resp.members.map((m) => GroupMemberModel.fromProto(m)).toList();
    final current = state;
    state = GroupLoaded(
      group: current is GroupLoaded
          ? current.group.copyWith(memberCount: members.length)
          : GroupModel(
              groupId: groupId,
              name: current is GroupLoaded ? current.group.name : groupId,
              ownerUid: 0,
              createdAt: 0,
            ),
      members: members,
      currentUserId: int.tryParse(_userId) ?? 0,
    );
  }
}

final groupNotifierProvider =
    NotifierProvider<GroupNotifier, GroupState>(GroupNotifier.new);
