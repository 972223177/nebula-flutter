import 'dart:async';

import '../../../core/services/grpc/cancel_token.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_status.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/services/push/push_event_dispatcher.dart';
import '../../../core/utils/pinyin_helper.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../features/conversation/data/conversation_id_utils.dart';
import '../../../features/conversation/data/repositories/conversation_repository_provider.dart';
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
// Notifier — SSOT 写法
// ==========================================================================
//
// 铁律:
// 1. build 中**只**订阅 friendsDao.watchAll + friendRequestsDao.watchPending
// 2. 写入路径(初始拉取 / push / accept/reject/delete)走 dao.upsert / dao.deleteById
// 3. hasUnreadRequests 由 reqs.isNotEmpty 推导(Stream 推 state)
class ContactNotifier extends Notifier<ContactState> {
  StreamSubscription<List<FriendModel>>? _friendsSub;
  StreamSubscription<List<FriendRequestModel>>? _reqsSub;
  final List<StreamSubscription> _pushSubs = [];
  bool _disposed = false;
  // 红点:Stream 推 state 时总是用 reqs.isNotEmpty 覆盖;本地 markRequestsRead
  // 仅在 session 范围内抑制(下次 Stream 推时会被重新计算)
  bool _sessionRead = false;

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  @override
  ContactState build() {
    // 监听鉴权状态
    final authStatus = ref.watch(authStatusProvider);
    _disposed = false;
    _sessionRead = false;

    // 清理旧订阅
    _friendsSub?.cancel();
    _reqsSub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    // 未登录
    if (authStatus != AuthStatus.authenticated) {
      ref.onDispose(() {
        _disposed = true;
        _friendsSub?.cancel();
        _reqsSub?.cancel();
        for (final s in _pushSubs) {
          s.cancel();
        }
        _pushSubs.clear();
      });
      return const ContactLoading();
    }

    final userIdInt = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
    final friendsDao = ref.watch(friendsDaoProvider);
    final reqsDao = ref.watch(friendRequestsDaoProvider);

    // 缓存最新 friends / reqs 给 _composeState 合并
    List<FriendModel> latestFriends = [];
    List<FriendRequestModel> latestReqs = [];

    void emitState() {
      if (_disposed) return;
      state = ContactLoaded(
        friends: latestFriends,
        incomingRequests: latestReqs,
        hasUnreadRequests: !_sessionRead && latestReqs.isNotEmpty,
        groupedFriends: groupFriendsByPinyin(latestFriends),
      );
    }

    // 唯一 state 写入点:Stream 回调
    _friendsSub = friendsDao.watchAll(_userId).listen((friends) {
      latestFriends = friends;
      emitState();
    });

    _reqsSub = reqsDao.watchPending(userIdInt).listen((reqs) {
      latestReqs = reqs;
      emitState();
    });

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onFriendRequest.listen((payload) {
      _onFriendRequest(payload, userIdInt);
    }));
    _pushSubs.add(dispatcher.onFriendAccepted.listen((payload) {
      _onFriendAccepted(payload, userIdInt);
    }));

    ref.onDispose(() {
      _disposed = true;
      _friendsSub?.cancel();
      _reqsSub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 — 写库,Stream 推 UI(不写 state)
    Future.microtask(() => _loadAll(userIdInt));

    return const ContactLoading();
  }

  // ─── 数据加载 ───

  Future<void> _loadAll(int userId) async {
    try {
      final repo = ref.read(friendRepositoryProvider);
      final reqResp = await repo.requests(cancelToken: CancelToken(), direction: FriendRequestDirection.BOTH);
      final friendsResp = await repo.list(cancelToken: CancelToken());
      final reqsDao = ref.read(friendRequestsDaoProvider);
      final friendsDao = ref.read(friendsDaoProvider);
      final userIdStr = userId.toString();

      // 好友请求(只 upsert PENDING/ACCEPTED/REJECTED,跳过临时状态)
      // 注意:FriendRequestItem proto 不含 toUid(toUid = 当前用户,即 userId)
      for (final r in reqResp.requests) {
        await reqsDao.upsert(FriendRequestModel(
          requestId: r.requestId.toInt(),
          fromUid: r.fromUid.toInt(),
          toUid: userId,
          fromUsername: r.fromUsername,
          fromAvatar: r.fromAvatar,
          message: r.message,
          status: r.status,
          createdAt: r.createdAt.toInt(),
        ));
      }

      // 好友列表
      for (final f in friendsResp.friends) {
        await friendsDao.upsert(
          FriendModel(
            uid: f.uid.toInt(),
            username: f.username,
            displayName: f.displayName,
            avatarUrl: f.avatarUrl,
            status: 'active',
            createdAt: f.createdAt.toInt(),
          ),
          userId: userIdStr,
        );
      }
    } catch (e) {
      if (_disposed) return;
      state = ContactError(message: '$e');
    }
  }

  // ─── Push 事件处理 — 全部走 dao.upsert ───

  Future<void> _onFriendRequest(dynamic payload, int toUid) async {
    // 新推送到达 → 重置已读标记，重新亮红点
    _sessionRead = false;
    final reqsDao = ref.read(friendRequestsDaoProvider);
    await reqsDao.upsert(FriendRequestModel(
      requestId: payload.requestId.toInt(),
      fromUid: payload.fromUid.toInt(),
      toUid: toUid,
      fromUsername: payload.fromUsername,
      fromAvatar: payload.fromAvatar,
      message: payload.message,
      status: 'PENDING',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _onFriendAccepted(dynamic payload, int toUid) async {
    // 重新拉取(简化:服务端推送后,本地可能缺新好友行)
    _loadAll(toUid);
  }

  // ─── 页面级刷新：每次进入页面 / 下拉刷新时强制拉取最新 ───
  //
  // 区别于 build() 的 _loadAll（首次 build 触发一次）：
  // - 页面级入口：FriendRequestPage / ContactListPage 进入时主动调
  // - 写入 Drift → Stream 推 UI（不走 state 直接 setState）
  // - 不抛错到 state：失败时只打日志，已有缓存仍可用
  Future<bool> refreshContacts() async {
    if (_disposed) return false;
    try {
      await _loadAll(ref.read(tokenManagerProvider).getCurrentUserId() ?? 0);
      return state is! ContactError;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshRequests() async {
    if (_disposed) return;
    try {
      final repo = ref.read(friendRepositoryProvider);
      final reqResp = await repo.requests(cancelToken: CancelToken(), direction: FriendRequestDirection.BOTH);
      if (_disposed) return;
      final reqsDao = ref.read(friendRequestsDaoProvider);
      final userId = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
      for (final r in reqResp.requests) {
        await reqsDao.upsert(FriendRequestModel(
          requestId: r.requestId.toInt(),
          fromUid: r.fromUid.toInt(),
          toUid: userId,
          fromUsername: r.fromUsername,
          fromAvatar: r.fromAvatar,
          message: r.message,
          status: r.status,
          createdAt: r.createdAt.toInt(),
        ));
      }
    } catch (e) {
      // 失败时保留缓存，仅打日志（页面有兜底 UI）
      if (!_disposed) {
        // ignore: avoid_print
        print('[ContactNotifier] refreshRequests 失败: $e');
      }
    }
  }

  // ─── 用户操作 ───

  Future<SearchUserResp> searchUser(String keyword) async {
    final repo = ref.read(friendRepositoryProvider);
    return repo.searchUser(cancelToken: CancelToken(), keyword);
  }

  Future<FriendBatchCheckRelationResp> batchCheckRelations(List<int> uids) async {
    final repo = ref.read(friendRepositoryProvider);
    return repo.batchCheck(cancelToken: CancelToken(), uids);
  }

  Future<void> addFriend(int toUid, {String? message}) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.add(cancelToken: CancelToken(), toUid, message: message);
  }

  Future<void> acceptRequest(int requestId) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.accept(cancelToken: CancelToken(), requestId);
    // 本地状态:把请求标记为 ACCEPTED,Stream 推 UI
    final reqsDao = ref.read(friendRequestsDaoProvider);
    final current = state;
    if (current is ContactLoaded) {
      final existing = current.incomingRequests
          .where((r) => r.requestId == requestId)
          .firstOrNull;
      if (existing != null) {
        await reqsDao.upsert(existing.copyWith(status: 'ACCEPTED'));
      }
    }
  }

  Future<void> rejectRequest(int requestId) async {
    final repo = ref.read(friendRepositoryProvider);
    await repo.reject(cancelToken: CancelToken(), requestId);
    final reqsDao = ref.read(friendRequestsDaoProvider);
    final current = state;
    if (current is ContactLoaded) {
      final existing = current.incomingRequests
          .where((r) => r.requestId == requestId)
          .firstOrNull;
      if (existing != null) {
        await reqsDao.upsert(existing.copyWith(status: 'REJECTED'));
      }
    }
  }

  Future<void> deleteFriend(int uid) async {
    final currentUid =
        ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
    final repo = ref.read(friendRepositoryProvider);
    await repo.delete(cancelToken: CancelToken(), uid);
    // 删除好友 → 同步删除本地 + remote 会话
    if (currentUid > 0) {
      final convId = ConversationIdUtils.buildPrivateConversationId(currentUid, uid);
      final convRepo = ref.read(conversationRepositoryProvider);
      final convDao = ref.read(conversationsDaoProvider);
      try {
        await convRepo.delete(convId, cancelToken: CancelToken());
      } catch (_) {
        // remote 删除失败不阻塞本地清理
      }
      await convDao.deleteById(convId);
    }
    final friendsDao = ref.read(friendsDaoProvider);
    await friendsDao.deleteById(uid, userId: _userId);
  }

  void markRequestsRead() {
    _sessionRead = true;
    // 立即更新当前 state 中的红点,Stream 推新数据时会被覆盖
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

  // 供 ReconnectCompensationService 调用
  void onFriendsRefreshed(FriendRequestsResp requests, FriendListResp friends) {
    // 重新走 dao.upsert 路径(简化:触发 _loadAll)
    final userIdInt = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
    _loadAll(userIdInt);
  }
}

final contactNotifierProvider =
    NotifierProvider<ContactNotifier, ContactState>(ContactNotifier.new);
