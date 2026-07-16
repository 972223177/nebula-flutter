import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_status.dart';
import '../../../core/services/grpc/cancel_scope.dart';
import '../../../core/services/grpc/cancel_token.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/services/push/push_event_dispatcher.dart';
import '../../../core/utils/list_content_equality.dart';
import '../../../core/utils/nebula_logger.dart';
import '../../../core/utils/pinyin_helper.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../features/conversation/data/conversation_id_utils.dart';
import '../../../features/conversation/data/repositories/conversation_repository_provider.dart';
import '../../../generated/nebula/friend/friend.pb.dart';
import '../../../generated/nebula/user/user.pb.dart';
import '../data/models/friend_model.dart';
import '../data/repositories/friend_repository_provider.dart';
import 'contact_push_handler.dart';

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

// 好友渲染相关字段投影(供 .distinctContent 去重用)。
//
// 仅投影影响展示/分组的字段(uid/username/displayName/avatarUrl/remark/status)。
// 好友流内容未变(如重连补偿重写相同好友)时,去重网关丢弃本次发射,跳过昂贵的
// groupFriendsByPinyin 重算(性能项 U5/B2)。createdAt 不投影(不影响展示)。字段均为
// 基础可发送类型,可直接跨 isolate。
List<Object?> _friendKeys(FriendModel f) => [
      f.uid,
      f.username,
      f.displayName,
      f.avatarUrl,
      f.remark,
      f.status,
    ];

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
// 内存副本(latestFriends/latestReqs)是性能必要的——Drift 仍是唯一真相源
// (写路径 SSOT 严格遵守),Notifier 内的副本仅作为"已推送给 UI 的数据快照"。
// 拼音分组经 _groupedCache 缓存:仅好友流(_friendsSub)变化时重算,请求流
// 变化(收申请/已读切换)复用上次结果,避免每次 Stream 推都重算
// groupFriendsByPinyin(性能项 U5/B2)。
class ContactNotifier extends Notifier<ContactState> with CancelScope<ContactState> {
  static final _log = const NebulaLogger('ContactNotifier');

  StreamSubscription<List<FriendModel>>? _friendsSub;
  StreamSubscription<List<FriendRequestModel>>? _reqsSub;
  final List<StreamSubscription> _pushSubs = [];
  // 红点:实例字段保存 session 内的"已读"标记,build() 首次执行时
  // 重置为 false 避免循环依赖(Stream 推 state 时读取该字段)。
  bool _sessionRead = false;
  // 拼音分组缓存：仅在好友流变化时由 _friendsSub 重算，请求流变化复用，
  // 避免每次推送都重算 groupFriendsByPinyin（性能项 U5/B2）。
  Map<String, List<FriendModel>> _groupedCache = const {};
  late final _pushHandler = ContactPushHandler(
    ref: ref,
    getUserId: () => _userId,
    resetSessionRead: () => _sessionRead = false,
    log: _log,
  );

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

    // 统一收敛 userId 取值到单点，避免 _userId 字符串('0') 与 userIdInt(0)
    // 在 getCurrentUserId 为 null 的边缘下不一致（CG5）。
    final rawUid = ref.read(tokenManagerProvider).getCurrentUserId();
    final userIdInt = rawUid ?? 0;
    final userId = userIdInt.toString();
    final friendsDao = ref.watch(friendsDaoProvider);
    final reqsDao = ref.watch(friendRequestsDaoProvider);
    // 新会话/重订阅：清空上一次分组缓存，待好友流重新推入后重算。
    _groupedCache = const {};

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
        groupedFriends: _groupedCache,
      );
    }

    // 唯一 state 写入点:Stream 回调
    // 去重网关:.distinctContent 在进 emitState 之前丢弃"内容未变重发"(如重连补偿
    // 重写相同好友),从而跳过昂贵的 groupFriendsByPinyin 重算(性能项 U5/B2)。
    _friendsSub = friendsDao.watchAll(userId).distinctContent(_friendKeys).listen(
      (friends) {
        latestFriends = friends;
        _groupedCache = groupFriendsByPinyin(friends); // 仅好友内容变化才重算拼音
        emitState();
      },
    );

    _reqsSub = reqsDao.watchPending(userIdInt).listen((reqs) {
      latestReqs = reqs;
      emitState();
    });

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onFriendRequest.listen((payload) {
      _pushHandler.onFriendRequest(payload, userIdInt);
    }));
    _pushSubs.add(dispatcher.onFriendAccepted.listen((payload) {
      _pushHandler.onFriendAccepted(payload, userIdInt);
    }));

    ref.onDispose(() {
      _friendsSub?.cancel();
      _reqsSub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 — 写库,Stream 推 UI(不写 state)
    Future.microtask(() => _loadAll(userIdInt, token));

    return const ContactLoading();
  }

  // ─── 数据加载 ───

  Future<void> _loadAll(int userId, ReadOnlyCancelToken token) async {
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
    // 批量 upsert:把 N 条逐条 IO 合并为单事务(性能项 B4)。
    await reqsDao.upsertBatch(reqResp.requests.map((r) => FriendRequestModel(
          requestId: r.requestId.toInt(),
          fromUid: r.fromUid.toInt(),
          toUid: userId,
          fromUsername: r.fromUsername,
          fromAvatar: r.fromAvatar,
          message: r.message,
          status: r.status,
          createdAt: r.createdAt.toInt(),
        )).toList(growable: false));

    // 好友列表(批量 upsert,同上)
    await friendsDao.upsertBatch(
      friendsResp.friends
          .map((f) => FriendModel(
                uid: f.uid.toInt(),
                username: f.username,
                displayName: f.displayName,
                avatarUrl: f.avatarUrl,
                status: 'active',
                createdAt: f.createdAt.toInt(),
              ))
          .toList(growable: false),
      userId: userIdStr,
    );
  }

  // ─── 页面级刷新：每次进入页面 / 下拉刷新时强制拉取最新 ───
  //
  // 区别于 scopedBuild() 的 _loadAll（首次 build 触发一次）：
  // - 页面级入口：FriendRequestPage / ContactListPage 进入时主动调
  // - 写入 Drift → Stream 推 UI（不走 state 直接 setState）
  // - 不抛错到 state：失败时只打日志，已有缓存仍可用
  // - 调用方传入 cancelToken：页面离开时 token.cancel() 中断未完成请求
  Future<bool> refreshContacts({ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    try {
      await _loadAll(ref.read(tokenManagerProvider).getCurrentUserId() ?? 0, token);
      return state is! ContactError;
    } catch (e) {
      _log.debug('加载联系人列表失败: $e');
      return false;
    }
  }

  Future<void> refreshRequests({ReadOnlyCancelToken? cancelToken}) async {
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
      // 批量 upsert:把 N 条逐条 IO 合并为单事务(性能项 B4)
      await reqsDao.upsertBatch(reqResp.requests.map((r) => FriendRequestModel(
            requestId: r.requestId.toInt(),
            fromUid: r.fromUid.toInt(),
            toUid: userId,
            fromUsername: r.fromUsername,
            fromAvatar: r.fromAvatar,
            message: r.message,
            status: r.status,
            createdAt: r.createdAt.toInt(),
          )).toList(growable: false));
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

  Future<SearchUserResp> searchUser(String keyword, {ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    return repo.searchUser(cancelToken: token, keyword);
  }

  Future<FriendBatchCheckRelationResp> batchCheckRelations(
      List<int> uids, {ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    return repo.batchCheck(cancelToken: token, uids);
  }

  Future<void> addFriend(int toUid,
      {String? message, ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    await repo.add(cancelToken: token, toUid, message: message);
  }

  Future<void> acceptRequest(int requestId, {ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    await repo.accept(cancelToken: token, requestId);
    if (token.isCancelled) return;
    // 直接按 requestId 写库(status='ACCEPTED'),不依赖内存 state。
    // 由于 friend_requests 表没有按 requestId 唯一查询的便捷方法,
    // 这里用 customUpdate 做原子更新(避免 read-modify-write 竞态)。
    final reqsDao = ref.read(friendRequestsDaoProvider);
    await reqsDao.updateStatus(requestId: requestId, status: 'ACCEPTED');
    // 镜像 onFriendAccepted：本地预写好友行,避免 FRIEND_ACCEPTED push
    // 丢失/离线时好友不落地。先按 requestId 反查 fromUid,再走 userBatchGet 落库。
    final req = await reqsDao.findByRequestId(requestId);
    if (req != null && req.fromUid > 0) {
      await _pushHandler.ensureFriendRow(req.fromUid);
    }
  }

  Future<void> rejectRequest(int requestId, {ReadOnlyCancelToken? cancelToken}) async {
    final token = cancelToken ?? this.cancelToken;
    final repo = ref.read(friendRepositoryProvider);
    await repo.reject(cancelToken: token, requestId);
    if (token.isCancelled) return;
    final reqsDao = ref.read(friendRequestsDaoProvider);
    await reqsDao.updateStatus(requestId: requestId, status: 'REJECTED');
  }

  Future<void> deleteFriend(int uid, {ReadOnlyCancelToken? cancelToken}) async {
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
      } catch (e) {
        _log.debug('远端删除会话失败: $e');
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
