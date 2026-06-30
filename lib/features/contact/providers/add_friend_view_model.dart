import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../generated/nebula/friend/friend.pb.dart';
import '../../../generated/nebula/friend/friend.pbenum.dart';
import '../../../generated/nebula/user/user.pb.dart';
import 'contact_notifier.dart';

// ==========================================================================
// 添加好友页状态
// ==========================================================================

sealed class AddFriendPageState {
  const AddFriendPageState();
}

class AddFriendPageIdle extends AddFriendPageState {
  const AddFriendPageIdle();
}

class AddFriendPageSearching extends AddFriendPageState {
  const AddFriendPageSearching();
}

class AddFriendPageResults extends AddFriendPageState {
  final List<UserBrief> users;
  final int? addingUid;
  final Map<int, FriendRelationStatus> statuses;
  final String? errorMessage;
  final String? successMessage;

  const AddFriendPageResults({
    required this.users,
    this.addingUid,
    this.statuses = const {},
    this.errorMessage,
    this.successMessage,
  });

  bool isAdding(int uid) => addingUid == uid;

  /// 是否已发送申请（服务端判断）。
  bool isRequestSent(int uid) =>
      statuses[uid] == FriendRelationStatus.PENDING_SENT;

  /// 是否已是好友。
  bool isFriend(int uid) => statuses[uid] == FriendRelationStatus.FRIEND;

  /// 是否可添加（无关系 或 已被拒绝）。
  bool canAdd(int uid) {
    final s = statuses[uid];
    return s == null || s == FriendRelationStatus.NONE || s == FriendRelationStatus.REJECTED;
  }
}

class AddFriendPageSearchError extends AddFriendPageState {
  final String message;
  const AddFriendPageSearchError(this.message);
}

// ==========================================================================
// AddFriendNotifier — ViewModel（autoDispose）
// ==========================================================================

class AddFriendNotifier extends Notifier<AddFriendPageState> {
  Timer? _debounce;

  @override
  AddFriendPageState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const AddFriendPageIdle();
  }

  void onSearchChanged(String keyword) {
    _debounce?.cancel();
    if (keyword.trim().isEmpty) {
      state = const AddFriendPageIdle();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _doSearch(keyword.trim());
    });
  }

  Future<void> _doSearch(String keyword) async {
    state = const AddFriendPageSearching();
    try {
      final resp = await ref
          .read(contactNotifierProvider.notifier)
          .searchUser(keyword);
      final users = resp.users.toList();
      // 先展示搜索结果（无关系状态），再异步拉取关系
      state = AddFriendPageResults(users: users);
      _fetchStatusesAsync(users);
    } catch (e) {
      state = AddFriendPageSearchError('$e');
    }
  }

  /// 异步拉取关系状态并更新结果。
  Future<void> _fetchStatusesAsync(List<UserBrief> users) async {
    final uids = users.map((u) => u.uid.toInt()).toList();
    if (uids.isEmpty) return;
    try {
      final resp = await ref
          .read(contactNotifierProvider.notifier)
          .batchCheckRelations(uids)
          .timeout(const Duration(seconds: 5));
      final statuses = {
        for (final item in resp.items) item.uid.toInt(): item.status,
      };
      final current = state;
      if (current is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: current.users,
          statuses: statuses,
        );
      }
    } catch (_) {
      // batchCheck 不可用时静默降级（用户仍可搜人，仅缺少关系提示）
    }
  }

  /// 发送好友申请。
  Future<void> addFriend(int toUid) async {
    final current = state;
    if (current is! AddFriendPageResults) return;

    state = AddFriendPageResults(
      users: current.users,
      statuses: current.statuses,
      addingUid: toUid,
    );

    try {
      await ref
          .read(contactNotifierProvider.notifier)
          .addFriend(toUid, message: '你好');
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          statuses: {...updated.statuses, toUid: FriendRelationStatus.PENDING_SENT},
          successMessage: '好友申请已发送',
        );
      }
    } catch (e) {
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          statuses: updated.statuses,
          errorMessage: '添加失败: $e',
        );
      }
    }
  }

  void clearError() {
    final current = state;
    if (current is AddFriendPageResults && current.errorMessage != null) {
      state = AddFriendPageResults(
        users: current.users,
        statuses: current.statuses,
        successMessage: current.successMessage,
      );
    }
  }

  void clearSuccess() {
    final current = state;
    if (current is AddFriendPageResults && current.successMessage != null) {
      state = AddFriendPageResults(
        users: current.users,
        statuses: current.statuses,
        errorMessage: current.errorMessage,
      );
    }
  }
}

final addFriendViewModelProvider =
    NotifierProvider.autoDispose<AddFriendNotifier, AddFriendPageState>(
  AddFriendNotifier.new,
);
