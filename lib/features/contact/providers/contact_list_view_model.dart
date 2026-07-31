import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';

// ==========================================================================
// 联系人列表页状态
// ==========================================================================

sealed class ContactListPageState {
  const ContactListPageState();
}

class ContactListPageLoading extends ContactListPageState {
  const ContactListPageLoading();
}

class ContactListPageError extends ContactListPageState {
  final String message;
  const ContactListPageError(this.message);
}

class ContactListPageReady extends ContactListPageState {
  final List<FriendModel> friends;
  final Map<String, List<FriendModel>> groupedFriends;
  final bool hasUnreadRequests;

  const ContactListPageReady({
    required this.friends,
    required this.groupedFriends,
    required this.hasUnreadRequests,
  });
}

// ==========================================================================
// ContactListPageNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 内部 watch contactNotifierProvider（全局）→ 映射为页面 state。
// 副作用（markRequestsRead）在 ViewModel 内完成，Widget 只传回调。
class ContactListPageNotifier extends Notifier<ContactListPageState> with CancelScope<ContactListPageState> {
  @override
  ContactListPageState scopedBuild() {
    final contact = ref.watch(contactNotifierProvider);

    if (contact is ContactLoaded) {
      return ContactListPageReady(
        friends: contact.friends,
        groupedFriends: contact.groupedFriends,
        hasUnreadRequests: contact.hasUnreadRequests,
      );
    }
    if (contact is ContactError) return ContactListPageError(contact.message);
    return const ContactListPageLoading();
  }

  /// 标记好友申请已读（清红点）。
  void markRequestsRead() {
    ref.read(contactNotifierProvider.notifier).markRequestsRead();
  }

  /// 下拉刷新联系人列表。
  /// 返回 `true` 表示成功，`false` 表示失败。
  Future<bool> refresh() async {
    final token = cancelToken;
    return (await ref.read(contactNotifierProvider.notifier).refreshContacts(cancelToken: token)) ?? false;
  }
}

final contactListPageViewModelProvider =
    NotifierProvider.autoDispose<ContactListPageNotifier,
        ContactListPageState>(ContactListPageNotifier.new);
