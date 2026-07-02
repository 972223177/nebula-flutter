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
// State — Phase 7 群信息完整 SSOT 改造
// ==========================================================================
//
// 设计决策:
// - 群元数据(GroupModel): 仍由 `conversations` 表 SSOT 化(已存在,Phase 2 SSOT),
//   group_notifier 持有 group 摘要(用于 push 事件触发的本地状态更新,如
//   GROUP_UPDATED 改 name、GROUP_DISSOLVED 清空)。
// - 群成员列表: **不再** 在 `GroupState` 中持有副本,改由 UI 通过
//   [groupMembersDaoProvider].watchByGroup(groupId) 直接订阅 Drift stream
//   (DAO 边界即 SSOT 边界)。
// - 这消除了"group_notifier.members 与 group_members db 行不一致"的所有路径
//   (push 事件/RPC 拉取/重连补偿都直接写 db,UI 自然反映)。
//
// 旧 `GroupState.members` 字段已删除 — UI 端应:
// 1. `ref.watch(groupNotifierProvider)` 拿群元数据(`groupId`)
// 2. `ref.watch(groupMembersDaoProvider).watchByGroup(groupId)` 拿成员
// 3. 两者 sealed state 合并由 GroupInfoPageNotifier 处理

sealed class GroupState {
  const GroupState();
}

class GroupInitial extends GroupState {
  const GroupInitial();
}

class GroupLoading extends GroupState {
  const GroupLoading();
}

/// 群已加载(元数据已就绪,成员由 UI 侧通过 [groupMembersDaoProvider] 订阅)。
class GroupLoaded extends GroupState {
  final GroupModel group;
  final int currentUserId;

  const GroupLoaded({
    required this.group,
    this.currentUserId = 0,
  });
}

class GroupError extends GroupState {
  final String message;
  const GroupError({required this.message});
}

// ==========================================================================
// Notifier — 群元数据 SSOT(成员 SSOT 由 groupMembersDaoProvider 负责)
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
    _pushSubs.add(dispatcher.onGroupDissolved.listen((p) => _onGroupDissolved(p, token)));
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
        currentUserId: int.parse(_userId),
      );
      // 成员由调用方在 createGroup 完成后通过 loadGroup 单独拉取
      // (或新群暂时没有成员详情,需等群成员入群 push 触发)
      return resp;
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
      return null;
    }
  }

  /// 加载群信息(进入群信息页时调用)。
  ///
  /// **Phase 7 SSOT 流程**:
  /// 1. RPC 拉取成员列表 → `groupMembersDao.replaceFromProto` 整组写入 db
  /// 2. group_members 表更新 → UI 通过 watchByGroup 订阅自动 rebuild
  /// 3. group 元数据(name/avatarUrl)走 conversations 表 SSOT 路径
  ///
  /// **写入策略**:
  /// - 后端 `conversation/group_members` 直查 DB 拉取,**保证最新**
  /// - 因此用 `replaceFromProto`(整组替换)写入 group_members 表
  /// - 同时把每个成员的元数据 upsert 到 user_info 表(供 chat/contact 跨路径复用)
  Future<void> loadGroup(String groupId, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    state = const GroupLoading();
    try {
      final repo = ref.read(groupRepositoryProvider);
      final resp = await repo.groupMembers(cancelToken: token, groupId);
      if (token.isCancelled) return;

      // 整组写入 group_members(SSOT 唯一入口)
      await ref.read(groupMembersDaoProvider).replaceFromProto(
            groupId,
            resp,
            updatedAtMs: serverClock.nowMs(),
          );

      // 跨表传播:把每个成员的元数据 upsert 到 user_info 表,
      // 后续 chat/contact 路径查"对方名字"时(走 UserInfoDao.findByUid)直接命中。
      if (resp.members.isNotEmpty) {
        final userInfoDao = ref.read(userInfoDaoProvider);
        final now = serverClock.nowMs();
        for (final m in resp.members) {
          await userInfoDao.upsert(UserInfoModel(
            uid: m.uid.toInt(),
            username: m.username,
            displayName: m.displayName.isEmpty ? null : m.displayName,
            avatarUrl: m.avatarUrl.isEmpty ? null : m.avatarUrl,
            updatedAt: now,
          ));
        }
      }

      // 群元数据(从 conversations 表取 — SSOT 化)
      final currentState = state;
      final group = currentState is GroupLoaded
          ? currentState.group.copyWith(memberCount: resp.members.length)
          : GroupModel(
              groupId: groupId,
              name: await _getConversationName(groupId),
              ownerUid: int.parse(_userId),
              createdAt: 0,
              memberCount: resp.members.length,
            );

      state = GroupLoaded(
        group: group,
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
      // Phase 7 SSOT:踢人后立即删 db 行(不等 push),Stream 推 UI 反映
      await ref.read(groupMembersDaoProvider).deleteByGroupAndUid(groupId, uid);
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> leaveGroup(String groupId, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref.read(groupRepositoryProvider).leave(groupId, cancelToken: token);
      if (token.isCancelled) return;
      // 离开群:清空本群全部成员(本用户视角)
      await ref.read(groupMembersDaoProvider).deleteByGroup(groupId);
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
      if (current is GroupLoaded && current.group.groupId == groupId) {
        state = GroupLoaded(
          group: current.group.copyWith(name: name, avatarUrl: avatarUrl),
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

  void _onGroupDissolved(GroupDissolvedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    final current = state;
    if (current is GroupLoaded && current.group.groupId == payload.conversationId) {
      // 清空该群全部成员(群解散后任何成员都不属于该群)
      // 用 fire-and-forget,不阻塞 push 路径
      ref.read(groupMembersDaoProvider).deleteByGroup(payload.conversationId);
      state = const GroupInitial();
    }
  }

  Future<void> _onGroupUpdated(GroupUpdatedPayload payload) async {
    final current = state;
    if (current is GroupLoaded &&
        current.group.groupId == payload.conversationId) {
      state = GroupLoaded(
        group: current.group.copyWith(
          name: payload.name.isNotEmpty ? payload.name : null,
          avatarUrl: payload.avatarUrl.isNotEmpty ? payload.avatarUrl : null,
        ),
        currentUserId: current.currentUserId,
      );
    }

    // 同步写 conversations 表:让会话列表反映群名变更
    final dao = ref.read(conversationsDaoProvider);
    await dao.updateGroupMetadata(
      conversationId: payload.conversationId,
      name: payload.name,
      avatarUrl: payload.avatarUrl,
    );
  }

  /// MEMBER_JOINED push 携带 uids 列表(无单成员详情):
  /// 1. 立即删 group_members 中该群旧行(防 stale — 实际上不一定有 stale)
  /// 2. 重新拉取该群成员列表(走 RPC)
  ///
  /// 这里选择走 RPC 拉取而非"猜默认信息写 db",因为:
  /// - push 协议只给 uids,无 displayName/avatarUrl/role
  /// - 猜测会污染 db(SSOT 不能容忍脏数据)
  /// - 重新拉取保证一次到位
  void _onMemberJoined(MemberJoinedPayload payload, CancelToken token) {
    if (token.isCancelled) return;
    loadGroup(payload.conversationId, cancelToken: token);
  }

  /// MEMBER_LEFT / MEMBER_KICKED push:服务端已下成员关系,本地立即删 db 行
  /// (push 自带 uid,不需要再拉 RPC)。
  void _onMemberLeft(MemberLeftPayload payload) {
    ref.read(groupMembersDaoProvider).deleteByGroupAndUid(
          payload.conversationId,
          payload.uid.toInt(),
        );
  }

  void _onMemberKicked(MemberKickedPayload payload) {
    ref.read(groupMembersDaoProvider).deleteByGroupAndUid(
          payload.conversationId,
          payload.uid.toInt(),
        );
  }

  /// ReconnectCompensationService 兼容(Phase 1 遗留接口)。
  ///
  /// 同步签名是为了与 ReconnectCompensationService 的 fire-and-forget
  /// 回调兼容(原 `void` 签名),改 async 会导致 ref disposed 后访问 _userId
  /// 抛 StateError。
  ///
  /// **Phase 7 SSOT 改造**:重连补偿触发整组刷新 — 走 groupMembersDao
  /// .replaceFromProto 直接写 db,不再写 state 内存副本(已无该字段)。
  /// UI 通过 Drift stream 自动 rebuild。
  void onMembersUpdated(String groupId, GroupMembersResp resp) {
    // fire-and-forget:不让 push 路径阻塞,失败由下一次重连再试
    ref.read(groupMembersDaoProvider).replaceFromProto(
          groupId,
          resp,
          updatedAtMs: serverClock.nowMs(),
        );
  }
}

final groupNotifierProvider =
    NotifierProvider<GroupNotifier, GroupState>(GroupNotifier.new);
