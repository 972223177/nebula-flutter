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
  final String? errorMessage;
  final String? successMessage;

  const AddFriendPageResults({
    required this.users,
    this.addingUid,
    this.errorMessage,
    this.successMessage,
  });

  bool isAdding(int uid) => addingUid == uid;
}

class AddFriendPageSearchError extends AddFriendPageState {
  final String message;
  const AddFriendPageSearchError(this.message);
}

// ==========================================================================
// AddFriendNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 替换原 Widget 内 setState + Timer debounce 反模式。
// 搜索关键词由 Widget 传入（TextField 的 UI 状态保留在 Widget，但业务逻辑全在 ViewModel）。
class AddFriendNotifier extends Notifier<AddFriendPageState> {
  Timer? _debounce;

  @override
  AddFriendPageState build() {
    ref.onDispose(() => _debounce?.cancel());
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
      state = AddFriendPageResults(users: resp.users.toList());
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
      addingUid: toUid,
    );

    try {
      await ref
          .read(contactNotifierProvider.notifier)
          .addFriend(toUid, message: '你好');
      // 成功后保留列表 + 成功提示
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          successMessage: '好友申请已发送',
        );
      }
    } catch (e) {
      final updated = state;
      if (updated is AddFriendPageResults) {
        state = AddFriendPageResults(
          users: updated.users,
          errorMessage: '添加失败: $e',
        );
      }
    }
  }

  /// 消费一次性错误（Widget ref.listen 调用）。
  void clearError() {
    final current = state;
    if (current is AddFriendPageResults && current.errorMessage != null) {
      state = AddFriendPageResults(
        users: current.users,
        successMessage: current.successMessage,
      );
    }
  }

  /// 消费一次性成功提示（Widget ref.listen 调用）。
  void clearSuccess() {
    final current = state;
    if (current is AddFriendPageResults && current.successMessage != null) {
      state = AddFriendPageResults(
        users: current.users,
        errorMessage: current.errorMessage,
      );
    }
  }
}

final addFriendViewModelProvider =
    NotifierProvider.autoDispose<AddFriendNotifier, AddFriendPageState>(
  AddFriendNotifier.new,
);
