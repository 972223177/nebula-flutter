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
  final Map<int, int> requestIds; // uid → requestId (only PENDING_RECEIVED)
  final String? errorMessage;
  final String? successMessage;

  const AddFriendPageResults({
    required this.users,
    this.addingUid,
    this.statuses = const {},
    this.requestIds = const {},
    this.errorMessage,
    this.successMessage,
  });

  bool isAdding(int uid) => addingUid == uid;

  FriendRelationStatus statusOf(int uid) =>
      statuses[uid] ?? FriendRelationStatus.NONE;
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
  int _searchGen = 0;

  @override
  AddFriendPageState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const AddFriendPageIdle();
  }

  void onSearchChanged(String keyword) {
    _debounce?.cancel();
    if (keyword.trim().isEmpty) {
      _searchGen++;
      state = const AddFriendPageIdle();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _searchGen++;
      _doSearch(keyword.trim(), _searchGen);
    });
  }

  Future<void> _doSearch(String keyword, int gen) async {
    state = const AddFriendPageSearching();
    try {
      final resp = await ref
          .read(contactNotifierProvider.notifier)
          .searchUser(keyword)
          .timeout(const Duration(seconds: 5));
      if (_searchGen != gen) return;
      final users = resp.users.toList();
      // 立即展示搜索结果
      state = AddFriendPageResults(users: users);
      // 后台批量查询关系
      _fetchStatuses(users.map((u) => u.uid.toInt()).toList(), gen);
    } catch (e) {
      if (_searchGen != gen) return;
      state = AddFriendPageSearchError('$e');
    }
  }

  Future<void> _fetchStatuses(List<int> uids, int gen) async {
    if (uids.isEmpty) return;
    try {
      final resp = await ref
          .read(contactNotifierProvider.notifier)
          .batchCheckRelations(uids)
          .timeout(const Duration(seconds: 5));
      if (_searchGen != gen) return;
      final statuses = <int, FriendRelationStatus>{};
      final requestIds = <int, int>{};
      for (final item in resp.items) {
        final uid = item.uid.toInt();
        statuses[uid] = item.status;
        if (item.status == FriendRelationStatus.PENDING_RECEIVED) {
          requestIds[uid] = item.requestId.toInt();
        }
      }
      final current = state;
      if (current is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: current.users,
          statuses: statuses,
          requestIds: requestIds,
        );
      }
    } catch (_) {
      // batchCheck 超时/不可用 → 保留初始"添加"状态
    }
  }

  Future<void> addFriend(int toUid) async {
    final current = state;
    if (current is! AddFriendPageResults) return;

    state = AddFriendPageResults(
      users: current.users,
      statuses: current.statuses,
      requestIds: current.requestIds,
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
          requestIds: updated.requestIds,
          successMessage: '好友申请已发送',
        );
      }
    } catch (e) {
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          statuses: updated.statuses,
          requestIds: updated.requestIds,
          errorMessage: '添加失败: $e',
        );
      }
    }
  }

  /// 接受对方的好友申请（当前用户是被申请方）。
  Future<void> acceptReceivedRequest(int uid, int requestId) async {
    final current = state;
    if (current is! AddFriendPageResults) return;

    state = AddFriendPageResults(
      users: current.users,
      statuses: current.statuses,
      requestIds: current.requestIds,
      addingUid: uid,
    );

    try {
      await ref
          .read(contactNotifierProvider.notifier)
          .acceptRequest(requestId);
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          statuses: {...updated.statuses, uid: FriendRelationStatus.FRIEND},
          requestIds: updated.requestIds,
          successMessage: '已添加为好友',
        );
      }
    } catch (e) {
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          statuses: updated.statuses,
          requestIds: updated.requestIds,
          errorMessage: '接受失败: $e',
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
        requestIds: current.requestIds,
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
        requestIds: current.requestIds,
        errorMessage: current.errorMessage,
      );
    }
  }
}

final addFriendViewModelProvider =
    NotifierProvider.autoDispose<AddFriendNotifier, AddFriendPageState>(
  AddFriendNotifier.new,
);
