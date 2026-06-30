import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  final Set<int> sentUids;
  final String? errorMessage;
  final String? successMessage;

  const AddFriendPageResults({
    required this.users,
    this.addingUid,
    this.sentUids = const {},
    this.errorMessage,
    this.successMessage,
  });

  bool isAdding(int uid) => addingUid == uid;
  bool isSent(int uid) => sentUids.contains(uid);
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
    // 监听全局 ContactNotifier，DB 中 outgoingRequests 变化时重建
    ref.watch(contactNotifierProvider);
    return const AddFriendPageIdle();
  }

  /// Widget 中 TextField.onChanged 调用此方法（300ms debounce）。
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
      state = AddFriendPageResults(
        users: resp.users.toList(),
        sentUids: _dbSentUids(),
      );
    } catch (e) {
      state = AddFriendPageSearchError('$e');
    }
  }

  /// 发送好友申请。
  Future<void> addFriend(int toUid) async {
    final current = state;
    if (current is! AddFriendPageResults) return;

    state = AddFriendPageResults(
      users: current.users,
      sentUids: current.sentUids,
      addingUid: toUid,
    );

    try {
      await ref
          .read(contactNotifierProvider.notifier)
          .addFriend(toUid, message: '你好');
      final updated = state;
      if (updated is AddFriendPageResults) {
        // DB sentUids + 本次新加的 uid（立即生效）
        final sentUids = {..._dbSentUids(), toUid};
        state = AddFriendPageResults(
          users: updated.users,
          sentUids: sentUids,
          successMessage: '好友申请已发送',
        );
      }
    } catch (e) {
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          sentUids: updated.sentUids,
          errorMessage: '添加失败: $e',
        );
      }
    }
  }

  /// 从 DB（outgoingRequests）读取已发送申请的目标 UID。
  Set<int> _dbSentUids() {
    final contact = ref.read(contactNotifierProvider);
    if (contact is ContactLoaded) {
      return contact.outgoingRequests.map((r) => r.toUid).toSet();
    }
    return {};
  }

  /// 消费一次性错误。
  void clearError() {
    final current = state;
    if (current is AddFriendPageResults && current.errorMessage != null) {
      state = AddFriendPageResults(
        users: current.users,
        sentUids: current.sentUids,
        successMessage: current.successMessage,
      );
    }
  }

  /// 消费一次性成功提示。
  void clearSuccess() {
    final current = state;
    if (current is AddFriendPageResults && current.successMessage != null) {
      state = AddFriendPageResults(
        users: current.users,
        sentUids: current.sentUids,
        errorMessage: current.errorMessage,
      );
    }
  }
}

final addFriendViewModelProvider =
    NotifierProvider.autoDispose<AddFriendNotifier, AddFriendPageState>(
  AddFriendNotifier.new,
);
