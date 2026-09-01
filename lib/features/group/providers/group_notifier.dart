import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pbenum.dart';
import 'package:nebula_flutter/core/models/user_info_model.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository_provider.dart';
import 'package:nebula_flutter/features/group/providers/group_push_handler.dart';
import 'package:nebula_flutter/features/group/providers/group_state.dart';

// 向后兼容：其他文件通过 group_notifier.dart 引用 GroupState 系列类。
export 'group_state.dart';

// ==========================================================================
// Notifier — 群元数据 SSOT(成员 SSOT 由 groupMembersDaoProvider 负责)
// ==========================================================================
//
// 业务方法接收外部 cancelToken：调用方(GroupInfoPageNotifier / CreateGroupPageNotifier
// 等 autoDispose)离开页面 → token.cancel() → 全局 Notifier 中途挂起的请求一并取消。
class GroupNotifier extends Notifier<GroupState> with CancelScope<GroupState> {
  final List<StreamSubscription> _pushSubs = [];
  late final _pushHandler = GroupPushHandler(
    ref: ref,
    getUserId: () => _userId,
    getState: () => state,
    setState: (s) => state = s,
    loadGroup: (id, {CancelToken? cancelToken}) =>
        loadGroup(id, cancelToken: cancelToken),
  );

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
    if (conv != null && conv.name != null && conv.name!.isNotEmpty) {
      return conv.name!;
    }
    // name 缺失(初始 sync 未带群名)→ 回退为"群聊"，避免在 UI 上显示 UUID。
    return conv != null ? '群聊' : groupId;
  }

  @override
  GroupState scopedBuild() {
    final token = cancelToken; // 闭包捕获本轮 build 的 token

    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(
      dispatcher.onGroupCreated.listen(
        (p) => _pushHandler.onGroupCreated(p, token),
      ),
    );
    _pushSubs.add(
      dispatcher.onGroupInvited.listen(
        (p) => _pushHandler.onGroupInvited(p, token),
      ),
    );
    _pushSubs.add(
      dispatcher.onGroupDissolved.listen(
        (p) => _pushHandler.onGroupDissolved(p, token),
      ),
    );
    _pushSubs.add(
      dispatcher.onGroupUpdated.listen(_pushHandler.onGroupUpdated),
    );
    _pushSubs.add(
      dispatcher.onMemberJoined.listen(
        (p) => _pushHandler.onMemberJoined(p, token),
      ),
    );
    _pushSubs.add(dispatcher.onMemberLeft.listen(_pushHandler.onMemberLeft));
    _pushSubs.add(
      dispatcher.onMemberKicked.listen(_pushHandler.onMemberKicked),
    );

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
    String name,
    List<int> memberUids, {
    CancelToken? cancelToken,
  }) => withCancelOrNull((token) async {
    final t = cancelToken ?? token;
    state = const GroupLoading();
    try {
      final repo = ref.read(groupRepositoryProvider);
      final resp = await repo.create(cancelToken: t, name, memberUids);
      state = GroupLoaded(
        group: GroupModel.fromCreate(resp, int.parse(_userId)),
        currentUserId: int.parse(_userId),
      );
      return resp;
    } catch (e) {
      state = GroupError(message: '$e');
      return null;
    }
  });

  /// 加载群信息(进入群信息页时调用)。
  ///
  /// 已加载同一群时**静默刷新**（不置 [GroupLoading]，避免进入页面闪骨架、
  /// 打断过渡动画——群信息页已由本地缓存秒开兜底）；仅首次进入 / 切换群 /
  /// 当前非 [GroupLoaded] 时才置 Loading。
  Future<void> loadGroup(String groupId, {CancelToken? cancelToken}) =>
      withCancel((token) async {
        final t = cancelToken ?? token;
        final current = state;
        if (current is! GroupLoaded || current.group.groupId != groupId) {
          state = const GroupLoading();
        }
        try {
          final repo = ref.read(groupRepositoryProvider);
          final resp = await repo.groupMembers(cancelToken: t, groupId);

          // 整组写入 group_members(SSOT 唯一入口)
          await ref
              .read(groupMembersDaoProvider)
              .replaceFromProto(
                groupId,
                resp,
                updatedAtMs: serverClock.nowMs(),
              );

          // 跨表传播:把每个成员的元数据 upsert 到 user_info 表
          if (resp.members.isNotEmpty) {
            final userInfoDao = ref.read(userInfoDaoProvider);
            final now = serverClock.nowMs();
            await userInfoDao.upsertBatch(
              resp.members
                  .map(
                    (m) => UserInfoModel(
                      uid: m.uid.toInt(),
                      username: m.username,
                      displayName: m.displayName.isEmpty ? null : m.displayName,
                      avatarUrl: m.avatarUrl.isEmpty ? null : m.avatarUrl,
                      updatedAt: now,
                    ),
                  )
                  .toList(growable: false),
            );
          }

    // 群元数据(从 conversations 表取 — SSOT 化)
    // ownerUid 必须从成员列表中真实群主(role=='owner')推导；
    // 绝不能取当前用户，否则所有成员都会被误判为群主、看到仅群主可见的
    // 操作入口(编辑群信息/解散群等)，直到调用接口才暴露 1404 权限错误。
    int? resolvedOwnerUid;
    for (final m in resp.members) {
      if (m.role == GroupMemberRole.OWNER) {
        resolvedOwnerUid = m.uid.toInt();
        break;
      }
    }
    final ownerUid = resolvedOwnerUid ?? int.parse(_userId);
    final currentUserId = int.parse(_userId);
    final currentState = state;
    final group = currentState is GroupLoaded
        ? currentState.group.copyWith(
            memberCount: resp.members.length,
            ownerUid: ownerUid,
          )
        : GroupModel(
            groupId: groupId,
            name: await _getConversationName(groupId),
            ownerUid: ownerUid,
            createdAt: 0,
            memberCount: resp.members.length,
          );

    state = GroupLoaded(group: group, currentUserId: currentUserId);
        } catch (e) {
          state = GroupError(message: '$e');
        }
      });

  Future<void> inviteMember(
    String groupId,
    List<int> uids, {
    CancelToken? cancelToken,
  }) => withCancel((token) async {
    final t = cancelToken ?? token;
    try {
      await ref
          .read(groupRepositoryProvider)
          .invite(groupId, uids, cancelToken: t);
    } catch (e) {
      // 局部写操作失败：保留全局 GroupLoaded（不污染），让群信息页的
      // groupInfoViewModel 捕获异常、展示错误并清除 operating 态；
      // 若当前本就不是 GroupLoaded（极少见），仍退化为全局错误态。
      if (state is! GroupLoaded) {
        state = GroupError(message: '$e');
      }
      rethrow;
    }
  });

  Future<void> kickMember(
    String groupId,
    int uid, {
    CancelToken? cancelToken,
  }) => withCancel((token) async {
    final t = cancelToken ?? token;
    try {
      await ref
          .read(groupRepositoryProvider)
          .kick(groupId, uid, cancelToken: t);
      // 踢人后立即删 db 行(不等 push),Stream 推 UI 反映
      await ref.read(groupMembersDaoProvider).deleteByGroupAndUid(groupId, uid);
    } catch (e) {
      // 局部写操作失败：保留全局 GroupLoaded（不污染），让群信息页的
      // groupInfoViewModel 捕获异常、展示错误并清除 operating 态；
      // 若当前本就不是 GroupLoaded（极少见），仍退化为全局错误态。
      if (state is! GroupLoaded) {
        state = GroupError(message: '$e');
      }
      rethrow;
    }
  });

  Future<void> leaveGroup(String groupId, {CancelToken? cancelToken}) =>
      withCancel((token) async {
        final t = cancelToken ?? token;
        try {
          await ref
              .read(groupRepositoryProvider)
              .leave(groupId, cancelToken: t);
          // 离开群:清空本群全部成员 + 删除本地群会话行
          await ref.read(groupMembersDaoProvider).deleteByGroup(groupId);
          await ref.read(conversationsDaoProvider).deleteById(groupId);
        } catch (e) {
          state = GroupError(message: '$e');
        }
      });

  Future<void> updateGroup(
    String groupId, {
    String? name,
    String? avatarUrl,
    CancelToken? cancelToken,
  }) => withCancel((token) async {
    final t = cancelToken ?? token;
    try {
      await ref
          .read(groupRepositoryProvider)
          .update(groupId, name: name, avatarUrl: avatarUrl, cancelToken: t);
      final current = state;
      if (current is GroupLoaded && current.group.groupId == groupId) {
        state = GroupLoaded(
          group: current.group.copyWith(name: name, avatarUrl: avatarUrl),
          currentUserId: current.currentUserId,
        );
      }
    } catch (e) {
      // 局部写操作失败：保留全局 GroupLoaded（不污染），让群信息页的
      // groupInfoViewModel 捕获异常、展示错误并清除 operating 态；
      // 若当前本就不是 GroupLoaded（极少见），仍退化为全局错误态。
      if (state is! GroupLoaded) {
        state = GroupError(message: '$e');
      }
      rethrow;
    }
  });

  // ─── Push 事件处理 → ContactPushHandler ───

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
    ref
        .read(groupMembersDaoProvider)
        .replaceFromProto(groupId, resp, updatedAtMs: serverClock.nowMs());
  }
}

final groupNotifierProvider = NotifierProvider<GroupNotifier, GroupState>(
  GroupNotifier.new,
);
