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
import 'group_push_handler.dart';
import 'group_state.dart';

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
    loadGroup: (id, {ReadOnlyCancelToken? cancelToken}) => loadGroup(id, cancelToken: cancelToken),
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
    _pushSubs.add(dispatcher.onGroupCreated.listen((p) => _pushHandler.onGroupCreated(p, token)));
    _pushSubs.add(dispatcher.onGroupInvited.listen((p) => _pushHandler.onGroupInvited(p, token)));
    _pushSubs.add(dispatcher.onGroupDissolved.listen((p) => _pushHandler.onGroupDissolved(p, token)));
    _pushSubs.add(dispatcher.onGroupUpdated.listen(_pushHandler.onGroupUpdated));
    _pushSubs.add(dispatcher.onMemberJoined.listen((p) => _pushHandler.onMemberJoined(p, token)));
    _pushSubs.add(dispatcher.onMemberLeft.listen(_pushHandler.onMemberLeft));
    _pushSubs.add(dispatcher.onMemberKicked.listen(_pushHandler.onMemberKicked));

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
      String name, List<int> memberUids, {ReadOnlyCancelToken? cancelToken}) async {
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
  ///
  /// **设置 Loading 态**:发出 RPC 前同步 `state = GroupLoading()`,触发所有 watch
  /// groupNotifierProvider 的 widget rebuild,展示 loading 过渡效果。
  /// CancelScope 已在 rebuild 时不再取消旧 token,因此 RPC 期间 rebuild 不会
  /// 误取消在途请求的 cancelToken,completer 正常完成,Future 不会挂起。
  /// Loading 态由调用方兜底时可自行选择引用(GroupInfoPageNotifier 通过
  /// ref.watch(groupNotifierProvider) 读取,群成员 stream
  /// 走 groupMembersDaoProvider.watchByGroup,不由本 state 驱动)。
  Future<void> loadGroup(String groupId, {ReadOnlyCancelToken? cancelToken}) async {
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
      // 批量 upsert:把 N 条逐条 IO 合并为单事务(性能项 B4)。
      if (resp.members.isNotEmpty) {
        final userInfoDao = ref.read(userInfoDaoProvider);
        final now = serverClock.nowMs();
        await userInfoDao.upsertBatch(resp.members.map((m) => UserInfoModel(
              uid: m.uid.toInt(),
              username: m.username,
              displayName: m.displayName.isEmpty ? null : m.displayName,
              avatarUrl: m.avatarUrl.isEmpty ? null : m.avatarUrl,
              updatedAt: now,
            )).toList(growable: false));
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

  Future<void> inviteMember(String groupId, List<int> uids, {ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref.read(groupRepositoryProvider).invite(groupId, uids, cancelToken: token);
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> kickMember(String groupId, int uid, {ReadOnlyCancelToken? cancelToken}) async {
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

  Future<void> leaveGroup(String groupId, {ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await ref.read(groupRepositoryProvider).leave(groupId, cancelToken: token);
      if (token.isCancelled) return;
      // 离开群:清空本群全部成员(本用户视角) + 删除本地群会话行。
      // conversationId == groupId(见 group_members_table.dart),删行后
      // 「我的群组」与「主会话列表」(均读 conversations 表)不再残留已退群,
      // 避免用户还能点进已退出的群(P1-4)。
      await ref.read(groupMembersDaoProvider).deleteByGroup(groupId);
      await ref.read(conversationsDaoProvider).deleteById(groupId);
    } catch (e) {
      if (!token.isCancelled) state = GroupError(message: '$e');
    }
  }

  Future<void> updateGroup(String groupId,
      {String? name, String? avatarUrl, ReadOnlyCancelToken? cancelToken}) async {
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
    ref.read(groupMembersDaoProvider).replaceFromProto(
          groupId,
          resp,
          updatedAtMs: serverClock.nowMs(),
        );
  }
}

final groupNotifierProvider =
    NotifierProvider<GroupNotifier, GroupState>(GroupNotifier.new);
