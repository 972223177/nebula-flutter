import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/cancel_scope.dart';
import '../../../core/services/grpc/cancel_token.dart';
import '../../../core/services/local/database_provider.dart';
import '../data/models/group_model.dart';
import '../providers/group_notifier.dart';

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
  /// 仅在本页 dispose 时取消的操作 token。
  ///
  /// 不走 CancelScope 的 rebuild 敏感 token:本 Notifier 监听 groupNotifierProvider,
  /// [loadGroup] 等会修改该全局 provider 状态并触发本页 rebuild,用 rebuild 敏感 token
  /// 会误取消在途请求(详见 [_nextOpToken])。
  CancelToken? _opToken;

  @override
  GroupInfoPageState scopedBuild() {
    // 仅本页 dispose 时取消在途操作(不使用 rebuild 敏感 token,见 [_nextOpToken])。
    ref.onDispose(() => _opToken?.cancel());
    // 群元数据: 全局 Notifier SSOT
    final groupState = ref.watch(groupNotifierProvider);

    if (_currentGroupId == null) {
      // 首次 build:等待 loadGroup(groupId) 触发
      if (groupState is GroupError) return GroupInfoPageError(groupState.message);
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

    if (groupState is! GroupLoaded) {
      return const GroupInfoPageLoading();
    }

    // 群元数据已就绪(groupNotifier 已 GroupLoaded),组合 members
    return GroupInfoPageReady(
      group: groupState.group,
      members: _members,
      currentUserId: groupState.currentUserId,
      isOwner: groupState.group.ownerUid == groupState.currentUserId,
      errorMessage: _errorMessage,
    );
  }

  // ─── 操作方法(委派给 groupNotifierProvider.notifier)───

  /// 生成一个仅在本页 dispose 时取消的 token。
  ///
  /// 不走 CancelScope 的 rebuild 敏感 token:本 Notifier 监听 groupNotifierProvider,
  /// [loadGroup] 等会把该全局 provider 置为 Loading/Loaded 并触发本页 rebuild,
  /// 若用 rebuild 敏感 token,rebuild 会误取消正在使用的 token → PendingPool 中在途
  /// 请求被移除 → 响应晚到时"收到未注册的响应"告警,且 completer 永不 complete 导致
  /// 首屏加载卡死。页面离开时由 [scopedBuild] 注册的 onDispose 统一取消该 token,
  /// 保留"离开页面取消在途请求"的设计意图。
  CancelToken _nextOpToken() {
    _opToken?.cancel();
    final token = CancelToken();
    _opToken = token;
    return token;
  }

  /// 加载群信息(进入页面时调用)。
  Future<void> loadGroup(String groupId) async {
    // 重置 members 缓存(切群时)
    if (_currentGroupId != groupId) {
      _members = const [];
      _membersSub?.cancel();
      _membersSub = null;
    }
    _currentGroupId = groupId;
    final token = _nextOpToken();
    await ref
        .read(groupNotifierProvider.notifier)
        .loadGroup(groupId, cancelToken: token);
  }

  /// 邀请成员。
  Future<void> inviteMember(String groupId, List<int> uids) async {
    final token = _nextOpToken();
    try {
      _setOperating('正在邀请...');
      await ref
          .read(groupNotifierProvider.notifier)
          .inviteMember(groupId, uids, cancelToken: token);
      if (token.isCancelled) return;
      await ref
          .read(groupNotifierProvider.notifier)
          .loadGroup(groupId, cancelToken: token);
      if (token.isCancelled) return;
      _errorMessage = null;
      _emit();
    } catch (e) {
      if (token.isCancelled) return;
      _patchError('邀请成员失败: $e');
    }
  }

  /// 踢出成员。
  Future<void> kickMember(String groupId, int uid) async {
    final token = _nextOpToken();
    try {
      _setOperating('正在踢出...');
      await ref
          .read(groupNotifierProvider.notifier)
          .kickMember(groupId, uid, cancelToken: token);
      if (token.isCancelled) return;
      _errorMessage = null;
      _emit();
    } catch (e) {
      if (token.isCancelled) return;
      _patchError('踢出成员失败: $e');
    }
  }

  /// 退出群聊。
  Future<void> leaveGroup(String groupId) async {
    final token = _nextOpToken();
    try {
      _setOperating('正在退出...');
      await ref
          .read(groupNotifierProvider.notifier)
          .leaveGroup(groupId, cancelToken: token);
      if (token.isCancelled) return;
      _errorMessage = null;
      _emit();
    } catch (e) {
      if (token.isCancelled) return;
      _patchError('退出群聊失败: $e');
    }
  }

  /// 更新群名称/头像。
  Future<void> updateGroup(String groupId, {String? name}) async {
    final token = _nextOpToken();
    try {
      _setOperating('正在保存...');
      await ref
          .read(groupNotifierProvider.notifier)
          .updateGroup(groupId, name: name, cancelToken: token);
      if (token.isCancelled) return;
      _errorMessage = null;
      _emit();
    } catch (e) {
      if (token.isCancelled) return;
      _patchError('更新群信息失败: $e');
    }
  }

  /// 消费一次性错误。
  void clearError() {
    _errorMessage = null;
    _emit();
  }

  void _setOperating(String message) {
    final groupState = ref.read(groupNotifierProvider);
    if (groupState is GroupLoaded) {
      state = GroupInfoPageReady(
        group: groupState.group,
        members: _members,
        currentUserId: groupState.currentUserId,
        isOwner: groupState.group.ownerUid == groupState.currentUserId,
        operatingMessage: message,
      );
    }
  }

  void _patchError(String message) {
    _errorMessage = message;
    _emit();
  }

  void _emit() {
    final groupState = ref.read(groupNotifierProvider);
    if (groupState is GroupLoaded) {
      state = GroupInfoPageReady(
        group: groupState.group,
        members: _members,
        currentUserId: groupState.currentUserId,
        isOwner: groupState.group.ownerUid == groupState.currentUserId,
        errorMessage: _errorMessage,
      );
    }
  }
}

final groupInfoViewModelProvider =
    NotifierProvider.autoDispose<GroupInfoPageNotifier, GroupInfoPageState>(
  GroupInfoPageNotifier.new,
);
