import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/models/group_member_model.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';

// ==========================================================================
// 群信息页状态(Phase 7 群信息完整 SSOT)
// ==========================================================================
//
// **数据流**:
// - 群元数据(GroupModel): `ref.watch(groupNotifierProvider)` 全局 Notifier
// - 成员列表: `groupMembersDaoProvider.watchByGroup(groupId)` Drift Stream
//   → ViewModel `build()` 中 `ref.listen` + 实例字段缓存(标准 MVN 模式)
// - 二者组合 → `GroupInfoPageReady`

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

  /// 非 null 时表示正在执行操作，工具栏按钮 disabled。
  final String? operatingMessage;

  const GroupInfoPageReady({
    required this.group,
    required this.members,
    required this.currentUserId,
    required this.isOwner,
    this.errorMessage,
    this.operatingMessage,
  });
}

/// 正在执行群操作（邀请/踢出/退出/编辑）。
class GroupInfoPageOperating extends GroupInfoPageState {
  final String opMessage;
  const GroupInfoPageOperating(this.opMessage);
}

// ==========================================================================
// GroupInfoPageNotifier — ViewModel(autoDispose)
// ==========================================================================
//
// **SSOT 来源**:
// - 群元数据: `ref.watch(groupNotifierProvider)`
// - 成员列表: `ref.listen(groupMembersDaoProvider.watchByGroup(groupId))`
//   副作用更新实例字段 `_members`,build() 读取(标准 MVN 模式,build 首次不可
//   读自身 state;实例字段无此限制)。
//
// 群 ID 通过 `loadGroup(groupId)` 写入 `_currentGroupId`,build 据此订阅。
// 首次 build 时未设置 → 状态为 Loading,等待首次 `loadGroup` 触发。
class GroupInfoPageNotifier extends Notifier<GroupInfoPageState>
    with CancelScope<GroupInfoPageState> {
  String? _errorMessage;
  String? _currentGroupId;
  List<GroupMemberModel> _members = const [];
  StreamSubscription<List<GroupMemberModel>>? _membersSub;

  /// 本地缓存拼出的群元数据（conversations 表行）——网络权威数据
  /// （[GroupNotifier] 的 GroupLoaded）就绪前用于秒开，避免闪骨架、
  /// 数据到达撞页面过渡动画。网络数据就绪后由 [scopedBuild] 接管。
  GroupModel? _localGroup;

  @override
  GroupInfoPageState scopedBuild() {
    // 群元数据: 全局 Notifier SSOT
    final groupState = ref.watch(groupNotifierProvider);

    if (_currentGroupId == null) {
      // 首次 build:等待 loadGroup(groupId) 触发
      if (groupState is GroupError) {
        return GroupInfoPageError(groupState.message);
      }
      return const GroupInfoPageLoading();
    }

    // 成员 stream: 首次进入或 groupId 变更时重新 listen
    final newGroupId = _currentGroupId!;
    final currentSub = _membersSub;
    if (currentSub == null) {
      _membersSub = ref
          .read(groupMembersDaoProvider)
          .watchByGroup(newGroupId)
          .listen((rows) {
            _members = rows;
            _emit();
          });
      // Provider dispose 时取消订阅,避免泄漏
      ref.onDispose(() {
        _membersSub?.cancel();
        _membersSub = null;
      });
    }

    // 网络权威数据已就绪(groupNotifier 已 GroupLoaded),组合 members
    if (groupState is GroupLoaded) {
      return _readyFrom(
        group: groupState.group,
        currentUserId: groupState.currentUserId,
        isOwner: groupState.group.ownerUid == groupState.currentUserId,
      );
    }

    // 网络数据未就绪(GroupInitial/GroupLoading/GroupError):
    // 用本地缓存拼的群元数据秒开(conversations 行必有,群列表页刚展示过),
    // 避免进入页面闪骨架、数据到达撞页面过渡动画。
    // ownerUid 未解析时为 -1 → isOwner 恒 false,仅群主可见入口不渲染,
    // 等网络权威数据就绪后由上方分支接管。
    if (_localGroup != null) {
      final currentUserId =
          ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
      return _readyFrom(
        group: _localGroup!,
        currentUserId: currentUserId,
        isOwner: _localGroup!.ownerUid == currentUserId,
      );
    }

    if (groupState is GroupError) {
      return GroupInfoPageError(groupState.message);
    }
    return const GroupInfoPageLoading();
  }

  // ─── 操作方法(委派给 groupNotifierProvider.notifier)───

  /// 加载群信息(进入页面时调用)。
  ///
  /// **本地缓存秒开**：`conversations` 表必有该群行(群列表页刚展示过同一行)，
  /// 立即用本地数据渲染 Ready(网络未就绪时由 [_localGroup] 兜底)，随后再
  /// 后台静默刷新([GroupNotifier.loadGroup] 同群已不再闪 Loading)——避免
  /// 进入页面闪骨架、数据到达撞上页面过渡动画造成卡顿。
  ///
  /// 注意：**不传页面级 [cancelToken]** 给全局 [groupNotifierProvider]。
  /// 全局 notifier 拥有自身稳定的生命周期 token（仅在 app 退出时取消），
  /// 入场加载由此 token 驱动，既不会被本 VM 因 rebuild 触发的 dispose
  /// 误取消（Riverpod 3.x rebuild→onDispose 语义），离开页面也不会
  /// 中断——群信息会落地到 `groupMembersDao` 缓存，符合预期。
  Future<void> loadGroup(String groupId) async {
    if (_currentGroupId != groupId) {
      _members = const [];
      _localGroup = null;
      _membersSub?.cancel();
      _membersSub = null;
    }
    _currentGroupId = groupId;
    final conv = await ref.read(conversationsDaoProvider).findById(groupId);
    if (conv != null) {
      _localGroup = GroupModel(
        groupId: groupId,
        name: (conv.name?.isNotEmpty ?? false) ? conv.name! : '群聊',
        avatarUrl: conv.avatarUrl,
        memberCount: _members.length,
        ownerUid: _resolveOwnerUid(),
        createdAt: 0,
      );
      _emit();
    }
    await ref.read(groupNotifierProvider.notifier).loadGroup(groupId);
  }

  /// 邀请成员。
  Future<void> inviteMember(String groupId, List<int> uids) =>
      withCancel((token) async {
        _setOperating('正在邀请...');
        try {
          await ref
              .read(groupNotifierProvider.notifier)
              .inviteMember(groupId, uids, cancelToken: token);
          await ref
              .read(groupNotifierProvider.notifier)
              .loadGroup(groupId, cancelToken: token);
          _errorMessage = null;
        } catch (e) {
          // 失败：记录错误并清除 operating 态(避免卡 loading)，由页面 SnackBar 展示
          _errorMessage = '$e';
        }
        _emit();
      });

  /// 踢出成员。
  Future<void> kickMember(String groupId, int uid) => withCancel((token) async {
    _setOperating('正在踢出...');
    try {
      await ref
          .read(groupNotifierProvider.notifier)
          .kickMember(groupId, uid, cancelToken: token);
      _errorMessage = null;
    } catch (e) {
      _errorMessage = '$e';
    }
    _emit();
  });

  /// 退出群聊。
  Future<void> leaveGroup(String groupId) => withCancel((token) async {
    _setOperating('正在退出...');
    try {
      await ref
          .read(groupNotifierProvider.notifier)
          .leaveGroup(groupId, cancelToken: token);
      _errorMessage = null;
    } catch (e) {
      _errorMessage = '$e';
    }
    _emit();
  });

  /// 更新群名称/头像。
  Future<void> updateGroup(String groupId, {String? name}) =>
      withCancel((token) async {
        _setOperating('正在保存...');
        try {
          await ref
              .read(groupNotifierProvider.notifier)
              .updateGroup(groupId, name: name, cancelToken: token);
          _errorMessage = null;
        } catch (e) {
          _errorMessage = '$e';
        }
        _emit();
      });

  /// 消费一次性错误。
  void clearError() {
    _errorMessage = null;
    _emit();
  }

  void _setOperating(String message) {
    final groupState = ref.read(groupNotifierProvider);
    if (groupState is GroupLoaded) {
      state = _readyFrom(
        group: groupState.group,
        currentUserId: groupState.currentUserId,
        isOwner: groupState.group.ownerUid == groupState.currentUserId,
        operatingMessage: message,
      );
    }
  }

  // ignore: unused_element
  void _patchError(String message) {
    _errorMessage = message;
    _emit();
  }

  void _emit() {
    final groupState = ref.read(groupNotifierProvider);
    if (groupState is GroupLoaded) {
      state = _readyFrom(
        group: groupState.group,
        currentUserId: groupState.currentUserId,
        isOwner: groupState.group.ownerUid == groupState.currentUserId,
      );
    } else if (_localGroup != null) {
      final currentUserId =
          ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
      state = _readyFrom(
        group: _localGroup!,
        currentUserId: currentUserId,
        isOwner: _localGroup!.ownerUid == currentUserId,
      );
    }
  }

  /// 组装 Ready 状态（统一注入 members / errorMessage / operatingMessage）。
  GroupInfoPageReady _readyFrom({
    required GroupModel group,
    required int currentUserId,
    required bool isOwner,
    String? operatingMessage,
  }) {
    return GroupInfoPageReady(
      group: group,
      members: _members,
      currentUserId: currentUserId,
      isOwner: isOwner,
      errorMessage: _errorMessage,
      operatingMessage: operatingMessage,
    );
  }

  /// 从本地成员列表推导群主 uid(role==OWNER)；无成员缓存时返回 -1
  /// (isOwner 恒 false,避免把 owner 误判为当前用户,误显示仅群主可见入口)。
  int _resolveOwnerUid() {
    for (final m in _members) {
      if (m.isOwner) return m.uid;
    }
    return -1;
  }
}

final groupInfoViewModelProvider =
    NotifierProvider.autoDispose<GroupInfoPageNotifier, GroupInfoPageState>(
      GroupInfoPageNotifier.new,
    );
