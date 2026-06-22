import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_status.dart';
import '../../../core/services/push/push_event_dispatcher.dart';
import '../../../core/utils/pinyin_helper.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../generated/nebula/friend/friend.pb.dart';
import '../../../generated/nebula/user/user.pb.dart';
import '../data/models/friend_model.dart';
import '../data/repositories/friend_repository_provider.dart';

// ==========================================================================
// State
// ==========================================================================

sealed class ContactState {
  const ContactState();
}

class ContactLoading extends ContactState {
  const ContactLoading();
}

class ContactLoaded extends ContactState {
  final List<FriendModel> friends;
  final List<FriendRequestModel> incomingRequests;
  final List<FriendRequestModel> outgoingRequests;
  final bool hasUnreadRequests;
  final Map<String, List<FriendModel>> groupedFriends;

  const ContactLoaded({
    required this.friends,
    this.incomingRequests = const [],
    this.outgoingRequests = const [],
    this.hasUnreadRequests = false,
    required this.groupedFriends,
  });
}

class ContactError extends ContactState {
  final String message;
  const ContactError({required this.message});
}

// ==========================================================================
// Notifier
// ==========================================================================

class ContactNotifier extends Notifier<ContactState> {
  final List<StreamSubscription> _subscriptions = [];

  @override
  ContactState build() {
    // 监听鉴权状态——切换用户/登录后触发 rebuild 重新加载数据
    final authStatus = ref.watch(authStatusProvider);

    // 未登录：跳过数据加载
    if (authStatus != AuthStatus.authenticated) {
      ref.onDispose(() {
        for (final sub in _subscriptions) sub.cancel();
        _subscriptions.clear();
      });
      return const ContactLoading();
    }

    // 已登录但已有订阅 → 旧订阅已被 onDispose 清理，这里安全重建
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();

    final dispatcher = ref.read(pushEventDispatcherProvider);
    _subscriptions.add(dispatcher.onFriendRequest.listen(_onFriendRequest));
    _subscriptions.add(dispatcher.onFriendAccepted.listen(_onFriendAccepted));

    ref.onDispose(() {
      for (final sub in _subscriptions) sub.cancel();
      _subscriptions.clear();
    });

    Future.microtask(() => _loadAll());

    return const ContactLoading();
  }

  // ─── 数据加载 ───

  Future<void> _loadAll() async {
    try {
      final repo = ref.read(friendRepositoryProvider);
      final requests = await repo.requests();
      final friends = await repo.list();
      _processData(requests, friends);
    } catch (e) {
      state = ContactError(message: '$e');
    }
  }

  void _processData(FriendRequestsResp reqResp, FriendListResp friendResp) {
    final incoming = reqResp.requests
        .where((r) => r.status == 'PENDING')
        .map((r) => FriendRequestModel(
              requestId: r.requestId.toInt(),
              fromUid: r.fromUid.toInt(),
              fromUsername: r.fromUsername,
              fromAvatar: r.fromAvatar,
              message: r.message,
              status: r.status,
              createdAt: r.createdAt.toInt(),
            ))
        .toList();

    final friends = friendResp.friends
        .map((f) => FriendModel(
              uid: f.uid.toInt(),
              username: f.username,
              displayName: f.displayName,
              avatarUrl: f.avatarUrl,
              status: 'active',
              createdAt: f.createdAt.toInt(),
            ))
        .toList();

    final grouped = groupFriendsByPinyin(friends);

    state = ContactLoaded(
      friends: friends,
      incomingRequests: incoming,
      hasUnreadRequests: incoming.isNotEmpty,
      groupedFriends: grouped,
    );
  }

  // ─── Push 事件处理 ───

  void _onFriendRequest(dynamic payload) {
    final current = state;
    if (current is ContactLoaded) {
      final newRequest = FriendRequestModel(
        requestId: payload.requestId.toInt(),
        fromUid: payload.fromUid.toInt(),
        fromUsername: payload.fromUsername,
        fromAvatar: payload.fromAvatar,
        message: payload.message,
        status: 'PENDING',
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      final updatedRequests = [...current.incomingRequests, newRequest];
      state = ContactLoaded(
        friends: current.friends,
        incomingRequests: updatedRequests,
        outgoingRequests: current.outgoingRequests,
        hasUnreadRequests: true,
        groupedFriends: current.groupedFriends,
      );
    }
  }

  void _onFriendAccepted(dynamic payload) {
    _loadAll();
  }

  // ─── 用户操作 ───

  Future<SearchUserResp> searchUser(String keyword) async {
    final repo = ref.read(friendRepositoryProvider);
    return repo.searchUser(keyword);
  }

  Future<void> addFriend(int toUid, {String? message}) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.add(toUid, message: message);
  }

  Future<void> acceptRequest(int requestId) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.accept(requestId);
    await _loadAll();
  }

  Future<void> rejectRequest(int requestId) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.reject(requestId);
    await _loadAll();
  }

  Future<void> deleteFriend(int uid) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.delete(uid);
    await _loadAll();
  }

  void markRequestsRead() {
    final current = state;
    if (current is ContactLoaded) {
      state = ContactLoaded(
        friends: current.friends,
        incomingRequests: current.incomingRequests,
        outgoingRequests: current.outgoingRequests,
        hasUnreadRequests: false,
        groupedFriends: current.groupedFriends,
      );
    }
  }

  // ─── 保留供 ReconnectCompensationService 调用 ───

  void onFriendsRefreshed(FriendRequestsResp requests, FriendListResp friends) {
    _processData(requests, friends);
  }
}

final contactNotifierProvider =
    NotifierProvider<ContactNotifier, ContactState>(ContactNotifier.new);
