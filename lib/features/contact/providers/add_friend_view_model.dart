import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/cancel_scope.dart';
import '../../../core/services/grpc/cancel_token.dart';
import '../../../core/utils/nebula_logger.dart';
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

class AddFriendNotifier extends Notifier<AddFriendPageState> with CancelScope<AddFriendPageState> {
  static final _log = NebulaLogger('AddFriendNotifier');
  Timer? _debounce;
  int _searchGen = 0;
  String? _lastKeyword;

  @override
  AddFriendPageState scopedBuild() {
    ref.onDispose(() => _debounce?.cancel());
    return const AddFriendPageIdle();
  }

  void onSearchChanged(String keyword) {
    final kw = keyword.trim();
    _lastKeyword = kw;
    _debounce?.cancel();
    if (kw.isEmpty) {
      _searchGen++;
      state = const AddFriendPageIdle();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _searchGen++;
      _doSearch(kw, _searchGen);
    });
  }

  /// 重新执行上一次搜索（供列表下拉刷新触发）。
  ///
  /// 无有效关键词（未搜索过 / 清空）时直接返回 false，不触发请求。
  Future<bool> refresh() async {
    final kw = _lastKeyword;
    if (kw == null || kw.isEmpty) return false;
    _searchGen++;
    await _doSearch(kw, _searchGen, resetToSearching: false);
    return true;
  }

  Future<void> _doSearch(String keyword, int gen, {bool resetToSearching = true}) async {
    // 捕获调用瞬间的 token，贯穿搜索/批量查询全链。
    // CancelScope 在 build 重建/页面离开时 cancel，PendingPool 移除对应 completer，
    // 后续 await 永不 resolve，状态写入全部跳过（无需在每个 await 后重复守卫）。
    final token = cancelToken;
    if (token.isCancelled) return;
    if (resetToSearching) state = const AddFriendPageSearching();
    try {
      final resp = await ref
          .read(contactNotifierProvider.notifier)
          .searchUser(keyword, cancelToken: token)
          .timeout(const Duration(seconds: 5));
      if (_searchGen != gen || token.isCancelled) return;
      final users = resp.users.toList();
      final statuses = await _fetchStatuses(
          users.map((u) => u.uid.toInt()).toList(), gen, token);
      if (_searchGen != gen || token.isCancelled) return;
      state = AddFriendPageResults(users: users, statuses: statuses);
    } catch (e) {
      if (_searchGen != gen || token.isCancelled) return;
      state = AddFriendPageSearchError('$e');
    }
  }

  Future<Map<int, FriendRelationStatus>> _fetchStatuses(
      List<int> uids, int gen, CancelToken token) async {
    if (uids.isEmpty) return {};
    try {
      final resp = await ref
          .read(contactNotifierProvider.notifier)
          .batchCheckRelations(uids, cancelToken: token)
          .timeout(const Duration(seconds: 5));
      if (_searchGen != gen || token.isCancelled) return {};
      final statuses = <int, FriendRelationStatus>{};
      for (final item in resp.items) {
        statuses[item.uid.toInt()] = item.status;
      }
      return statuses;
    } catch (e) {
      _log.debug('批量检查好友关系失败: $e');
      return {};
    }
  }

  Future<void> addFriend(int toUid) async {
    final token = cancelToken;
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
          .addFriend(toUid, message: '你好', cancelToken: token);
      if (token.isCancelled) return;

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
      if (token.isCancelled) return;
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
    final token = cancelToken;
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
          .acceptRequest(requestId, cancelToken: token);
      if (token.isCancelled) return;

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
      if (token.isCancelled) return;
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
