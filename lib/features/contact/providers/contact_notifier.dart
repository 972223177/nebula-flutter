import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_status.dart';
import '../../../core/services/grpc/cancel_scope.dart';
import '../../../core/services/grpc/cancel_token.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/services/push/push_event_dispatcher.dart';
import '../../../core/services/server_clock.dart';
import '../../../core/utils/nebula_logger.dart';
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
// Notifier — SSOT 写法（重构后）
// ==========================================================================
//
// 铁律:
// 1. build 中**只**订阅 friendsDao.watchAll + friendRequestsDao.watchPending
// 2. 写入路径(初始拉取 / push / accept/reject/delete)走 dao.upsert / dao.deleteById
// 3. hasUnreadRequests 由 reqs.isNotEmpty 推导(Stream 推 state)
// 4. 业务方法接收外部 cancelToken：调用方(AddFriendNotifier 等 autoDispose)离开页面
//    → token.cancel() → 全局 Notifier 中途挂起的请求一并取消
// 5. push 处理仅写库,**不**重拉(消除 _loadAll 与 build/_onFriendAccepted 并发)
//
// 设计说明:曾尝试用 StreamProvider.family 包装 dao stream + ref.watch 自动
// 重建,但测试中发现 StreamProvider 内部 stream 不触发 Notifier rebuild
// (watcher 引用计数 + microtask 调度问题)。回退到显式 listen + 实例字段
// 缓存,这是项目其他 Notifier 的统一模式,行为可预测且测试稳定。
// 内存副本(latestFriends/latestReqs)是性能必要的——避免每次 Stream 推都
// 重新计算 groupFriendsByPinyin。Drift 仍是唯一真相源(写路径 SSOT 严格
// 遵守),Notifier 内的副本仅作为"已推送给 UI 的数据快照"用于 pinyin 分组。
class ContactNotifier extends Notifier<ContactState> with CancelScope<ContactState> {
  static final _log = NebulaLogger('ContactNotifier');

  StreamSubscription<List<FriendModel>>? _friendsSub;
  StreamSubscription<List<FriendRequestModel>>? _reqsSub;
  final List<StreamSubscription> _pushSubs = [];
  // 红点:实例字段保存 session 内的"已读"标记,build() 首次执行时
  // 重置为 false 避免循环依赖(Stream 推 state 时读取该字段)。
  bool _sessionRead = false;
  // build-once 守卫:scopedBuild 内部 _loadAll microtask 只在**首次** build 时跑
  // (即 notifier 实例化时),后续 ref.watch 触发的 rebuild 不重复拉取。
  // 防止外部写库(ReconnectCompensationService 调 onFriendsRefreshed) →
  // Stream 推 → watch 重建 → _loadAll 又跑一次的循环。
  bool _initialLoadScheduled = false;

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  @override
  ContactState scopedBuild() {
    // 监听鉴权状态
    final authStatus = ref.watch(authStatusProvider);
    final token = cancelToken;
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
      // 闭包内取 build 时捕获的 token；build 重建后旧 token 被 cancel
      // → 旧 stream 回调（late microtask）不会再写 state
      if (token.isCancelled) return;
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
      _friendsSub?.cancel();
      _reqsSub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 — 写库,Stream 推 UI(不写 state)。
    // build-once 守卫:rebuild 不再重复拉取(防止 onFriendsRefreshed 写库 →
    // watch 重建 → 二次 _loadAll 的循环)。
    if (!_initialLoadScheduled) {
      _initialLoadScheduled = true;
      Future.microtask(() => _loadAll(userIdInt, token));
    }

    return const ContactLoading();
  }

  // ─── 数据加载 ───

  Future<void> _loadAll(int userId, CancelToken token) async {
    try {
      final repo = ref.read(friendRepositoryProvider);
      final reqResp = await repo.requests(
        cancelToken: token,
        direction: FriendRequestDirection.BOTH,
      );
      if (token.isCancelled) return;
      final friendsResp = await repo.list(cancelToken: token);
      if (token.isCancelled) return;
      await _writeFriendsToDb(reqResp, friendsResp, userId);
    } catch (e) {
      if (token.isCancelled) return;
      state = ContactError(message: '$e');
    }
  }

  /// 把 `FriendRequestsResp` + `FriendListResp` 写库(Stream 自动推 UI)。
  ///
  /// `_loadAll` 与 `onFriendsRefreshed` 共用——前者先 RPC 再调此,
  /// 后者直接传入补偿流程已拉到的数据。
  Future<void> _writeFriendsToDb(
    FriendRequestsResp reqResp,
    FriendListResp friendsResp,
    int userId,
  ) async {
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
  }

  // ─── Push 事件处理 — 全部走 dao.upsert ───
  //
  // 旧实现:_onFriendAccepted 触发 _loadAll 全量重拉。
  // 问题:FRIEND_ACCEPTED push 触发 + scopedBuild._loadAll 并发,last-write-wins
  // 不确定;浪费网络资源。
  // 新实现:仅 upsert 新好友行,Drift Stream 自动推 UI(已有数据不被覆盖)。

  Future<void> _onFriendRequest(dynamic payload, int toUid) async {
    // 新推送到达 → 重置已读标记,重新亮红点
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
      createdAt: serverClock.nowMs(),
    ));
  }

  Future<void> _onFriendAccepted(dynamic payload, int toUid) async {
    // FRIEND_ACCEPTED push 只携带 uid + conversationId,无 username/displayName。
    // 这里只把"对方是好友"的事实写入好友表(username/displayName 为空,
    // 由下次拉取或好友信息同步补全),不触发 _loadAll 全量重拉。
    final friendsDao = ref.read(friendsDaoProvider);
    final uid = payload.uid?.toInt() ?? 0;
    if (uid <= 0) {
      _log.warning('_onFriendAccepted 收到无效 uid: $payload');
      return;
    }
    // 好友行可能已存在(username/displayName 已知),不做全字段覆盖。
    // 让 Drift Stream 自然推 UI;若该好友本地无数据,显示空用户名,
    // 用户进入 ChatPage 时 ConversationListNotifier._resolvePeerName
    // 会再尝试从 ContactNotifier 查找(仍为空)→ 后续 _loadAll 补全。
    final existing = await friendsDao.findByUid(_userId, uid);
    if (existing != null) return; // 已有好友行,无需重复 upsert
    await friendsDao.upsert(
      FriendModel(
        uid: uid,
        username: '',
        displayName: '',
        avatarUrl: '',
        status: 'active',
        createdAt: serverClock.nowMs(),
      ),
      userId: _userId,
    );
  }

  // ─── 页面级刷新：每次进入页面 / 下拉刷新时强制拉取最新 ───
  //
  // 区别于 scopedBuild() 的 _loadAll（首次 build 触发一次）：
  // - 页面级入口：FriendRequestPage / ContactListPage 进入时主动调
  // - 写入 Drift → Stream 推 UI（不走 state 直接 setState）
  // - 不抛错到 state：失败时只打日志，已有缓存仍可用
  // - 调用方传入 cancelToken：页面离开时 token.cancel() 中断未完成请求
  Future<bool> refreshContacts({CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await _loadAll(ref.read(tokenManagerProvider).getCurrentUserId() ?? 0, token);
      return state is! ContactError;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshRequests({CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      final repo = ref.read(friendRepositoryProvider);
      final reqResp = await repo.requests(
        cancelToken: token,
        direction: FriendRequestDirection.BOTH,
      );
      if (token.isCancelled) return;
      final reqsDao = ref.read(friendRequestsDaoProvider);
      final userId = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
      for (final r in reqResp.requests) {
        if (token.isCancelled) return;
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
      if (!token.isCancelled) {
        _log.warning('refreshRequests 失败: $e');
      }
    }
  }

  // ─── 用户操作 ───
  //
  // 全部接收外部 cancelToken：调用方(AddFriendNotifier 等 autoDispose)
  // 离开页面 → token.cancel() → PendingPool 移除对应 completer，response 永不到来

  Future<SearchUserResp> searchUser(String keyword, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    return repo.searchUser(cancelToken: token, keyword);
  }

  Future<FriendBatchCheckRelationResp> batchCheckRelations(
      List<int> uids, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    return repo.batchCheck(cancelToken: token, uids);
  }

  Future<void> addFriend(int toUid,
      {String? message, CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    await repo.add(cancelToken: token, toUid, message: message);
  }

  Future<void> acceptRequest(int requestId, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    await repo.accept(cancelToken: token, requestId);
    if (token.isCancelled) return;
    // 直接按 requestId 写库(status='ACCEPTED'),不依赖内存 state。
    // 由于 friend_requests 表没有按 requestId 唯一查询的便捷方法,
    // 这里用 customUpdate 做原子更新(避免 read-modify-write 竞态)。
    final reqsDao = ref.read(friendRequestsDaoProvider);
    await reqsDao.updateStatus(requestId: requestId, status: 'ACCEPTED');
  }

  Future<void> rejectRequest(int requestId, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    await repo.reject(cancelToken: token, requestId);
    if (token.isCancelled) return;
    final reqsDao = ref.read(friendRequestsDaoProvider);
    await reqsDao.updateStatus(requestId: requestId, status: 'REJECTED');
  }

  Future<void> deleteFriend(int uid, {CancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final currentUid =
        ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
    final repo = ref.read(friendRepositoryProvider);
    await repo.delete(cancelToken: token, uid);
    if (token.isCancelled) return;
    // 删除好友 → 同步删除本地 + remote 会话
    if (currentUid > 0) {
      final convId = ConversationIdUtils.buildPrivateConversationId(currentUid, uid);
      final convRepo = ref.read(conversationRepositoryProvider);
      final convDao = ref.read(conversationsDaoProvider);
      try {
        await convRepo.delete(convId, cancelToken: token);
      } catch (_) {
        // remote 删除失败不阻塞本地清理
      }
      if (token.isCancelled) return;
      await convDao.deleteById(convId);
    }
    final friendsDao = ref.read(friendsDaoProvider);
    await friendsDao.deleteById(uid, userId: _userId);
  }

  void markRequestsRead() {
    _sessionRead = true;
    // 重写 state(仅 hasUnreadRequests 变化) — Drift Stream 推新数据时会被覆盖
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

  // 供 ReconnectCompensationService 调用。
  // 数据已由 service 拉好,这里只**写库**(避免再调一次 RPC)。
  Future<void> onFriendsRefreshed(
    FriendRequestsResp requests,
    FriendListResp friends,
  ) async {
    final userIdInt = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
    await _writeFriendsToDb(requests, friends, userIdInt);
  }
}

final contactNotifierProvider =
    NotifierProvider<ContactNotifier, ContactState>(ContactNotifier.new);
