import 'dart:async';

import '../../../core/services/grpc/cancel_token.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_compensation_service.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

// ==========================================================================
// State
// ==========================================================================

sealed class ConversationListState {
  const ConversationListState();
}

class ConvListLoading extends ConversationListState {
  const ConvListLoading();
}

class ConvListLoaded extends ConversationListState {
  final List<ConversationModel> conversations;
  const ConvListLoaded({required this.conversations});
}

class ConvListError extends ConversationListState {
  final String message;
  const ConvListError({required this.message});
}

// ==========================================================================
// Notifier — SSOT 写法
// ==========================================================================
//
// 铁律:
// 1. build() 中**只**订阅 dao.watchAll(userId) Stream,**不**持有内存副本
// 2. **唯一** state = Loaded(...) 写入点是 Stream 回调
// 3. 写入路径(初始拉取 / push / 用户操作)**只**调 dao.upsert(model),**不**写 state
// 4. 错误状态(Error)由 Repository 异常路径触发
class ConversationListNotifier extends Notifier<ConversationListState> {
  StreamSubscription<List<ConversationModel>>? _sub;
  final List<StreamSubscription> _pushSubs = [];
  bool _disposed = false;
  // build-once 守卫:_fetchFromServer microtask 只在**首次** build 时跑。
  // 防止外部写库(ReconnectCompensationService 调 onConversationsFetched) →
  // Stream 推 → watch 重建 → _fetchFromServer 又跑一次的循环。
  bool _initialFetchScheduled = false;

  @override
  ConversationListState build() {
    // 监听鉴权状态——切换用户/登录后触发 rebuild 重新加载数据
    final authStatus = ref.watch(authStatusProvider);
    _disposed = false;

    // 清理旧订阅(避免 push event 在切用户后泄漏)
    _sub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    // 未登录：跳过数据加载,返回空列表
    if (authStatus != AuthStatus.authenticated) {
      ref.onDispose(() {
        _disposed = true;
        _sub?.cancel();
        for (final s in _pushSubs) {
          s.cancel();
        }
        _pushSubs.clear();
      });
      return const ConvListLoaded(conversations: []);
    }

    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    final dao = ref.watch(conversationsDaoProvider);

    // 唯一 state 写入点:Stream 回调
    _sub = dao.watchAll(userId).listen((convs) {
      if (_disposed) return;
      final sorted = _sortConversations(convs);
      state = ConvListLoaded(conversations: sorted);
    });

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onChatMessage.listen((msg) {
      _onChatMessage(msg, userId);
    }));
    _pushSubs.add(dispatcher.onReadReceipt.listen((payload) {
      _onReadReceipt(payload, userId);
    }));

    ref.onDispose(() {
      _disposed = true;
      _sub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 — 写库,Stream 自动推 UI(不写 state)。
    // build-once 守卫:rebuild 不再重复拉取(防止 onConversationsFetched 写库 →
    // watch 重建 → 二次 _fetchFromServer 的循环)。
    if (!_initialFetchScheduled) {
      _initialFetchScheduled = true;
      Future.microtask(() => _fetchFromServer(userId, isBackground: false));
    }

    return const ConvListLoading();
  }

  /// 排序:未读优先 → lastUpdatedAt DESC
  List<ConversationModel> _sortConversations(List<ConversationModel> list) {
    final sorted = [...list];
    sorted.sort((a, b) {
      if (a.unreadCount > 0 && b.unreadCount == 0) return -1;
      if (a.unreadCount == 0 && b.unreadCount > 0) return 1;
      return b.lastUpdatedAt.compareTo(a.lastUpdatedAt);
    });
    return sorted;
  }

  Future<bool> _fetchFromServer(String userId,
      {bool isBackground = false}) async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      final resp = await repo.list(cancelToken: CancelToken());
      await _writeConversationsToDb(resp, userId);
      return true;
    } on UnauthorizedException {
      TokenService.route(ref);
      if (!isBackground && !_disposed) {
        state = ConvListError(message: '未授权，请重新登录');
      }
      return false;
    } catch (e) {
      if (!isBackground && !_disposed) {
        state = ConvListError(message: '$e');
      }
      return false;
    }
  }

  /// 把 `ConvListResp` 写库(Stream 自动推 UI)。
  ///
  /// `_fetchFromServer` 与 `onConversationsFetched` 共用——前者先 RPC 再调此,
  /// 后者直接传入补偿流程已拉到的数据。保留当前已缓存的未读计数,防止
  /// 服务端拉回时把本地未读清零。
  Future<void> _writeConversationsToDb(ConvListResp resp, String userId) async {
    final dao = ref.read(conversationsDaoProvider);
    final currentUserId = int.parse(userId);
    final Map<String, int> cachedUnread = {};
    final currentState = state;
    if (currentState is ConvListLoaded) {
      for (final c in currentState.conversations) {
        if (c.unreadCount > 0) cachedUnread[c.conversationId] = c.unreadCount;
      }
    }
    for (final pb in resp.conversations) {
      await dao.upsert(ConversationModel.fromProto(
        pb,
        userId: currentUserId,
        unreadCount: cachedUnread[pb.conversationId] ?? 0,
      ));
    }
  }

  Future<void> _onChatMessage(ChatMessage msg, String userId) async {
    final dao = ref.read(conversationsDaoProvider);
    final currentUserId = int.parse(userId);
    final currentState = state;

    // 关键判断:如果用户正在 chat 页面浏览该会话,新到达的消息
    // 不应累加未读数(用户已经在看)。退出 chat 页面后,push 到达
    // 才需要累加未读。
    final isCurrentlyViewing =
        ActiveChatRegistry.isActive(msg.conversationId);

    // 从当前 state 找已有会话(用于保留 displayName + 类型 + userId 等元数据)
    ConversationModel? existing;
    if (currentState is ConvListLoaded) {
      for (final c in currentState.conversations) {
        if (c.conversationId == msg.conversationId) {
          existing = c;
          break;
        }
      }
    }

    // 串行 await:必须先确保会话存在(upsert 一次性创建),再
    // incrementUnread。顺序错乱会导致"会话未创建时 incrementUnread
    // 影响 0 行"。
    if (existing == null) {
      // 首次 push 到达:创建会话,unreadCount=0(后续 increment 在此基础上累加)
      // 先查好友表拿名字(push payload 不带昵称,见 _resolvePeerName 注释)。
      // 查不到时 name 留 null,由 ConversationModel.displayName 回退到 conversationId;
      // 后续用户加好友时由 ContactNotifier 触发会话元数据更新。
      final peerName =
          await _resolvePeerName(msg.conversationId, currentUserId);
      final newModel = ConversationModel(
        conversationId: msg.conversationId,
        userId: currentUserId,
        type: 'single',
        name: peerName,
        lastMessagePreview: msg.content,
        lastMessageTs: msg.serverTs.toInt(),
        lastUpdatedAt: msg.serverTs.toInt(),
        unreadCount: 0,
      );
      await dao.upsert(newModel);
    } else {
      // 后续 push:只更新元数据,**不**覆盖 unreadCount(由 incrementUnread 维护)
      final updated = existing.copyWith(
        lastMessagePreview: msg.content,
        lastMessageTs: msg.serverTs.toInt(),
        lastUpdatedAt: msg.serverTs.toInt(),
      );
      await dao.upsert(updated, preserveUnreadCount: true);
    }

    // 未读累加:仅在"非活跃 chat"时执行,避免 read-modify-write 竞态。
    // 聊天页内的 push 消息只更新消息列表(messages 表),不增加未读;
    // 用户已经在看,不需要"未读"提示。
    if (!isCurrentlyViewing) {
      await dao.incrementUnread(msg.conversationId);
    }
  }

  /// 从 ContactNotifier 的已加载好友列表中查找 peer 的显示名。
  ///
  /// 对单聊会话 [conversationId] 格式为 "private:uid1:uid2"（兼容 "uid1_uid2"），
  /// 提取非当前用户的 uid 并从 friends 表查显示名。
  ///
  /// 注意:[ChatMessage] push payload **只带 senderUid,不带昵称**,所以 push
  /// 创建新会话时必须从 db 查"对方名字"。改用 [FriendsDao.findByUid] 而
  /// 不是 `ref.read(contactNotifierProvider)` 拿内存,避免跨 Notifier 读业务
  /// 数据(违反 SSOT)。
  /// 未找到时返回 `null`(可能不是好友),由 [ConversationModel.displayName]
  /// 回退到 conversationId。
  Future<String?> _resolvePeerName(
      String conversationId, int currentUserId) async {
    final peerUid = ConversationIdUtils.extractPeerUid(
      conversationId,
      currentUserId,
    );
    if (peerUid == null) return null;

    final friendsDao = ref.read(friendsDaoProvider);
    final friend = await friendsDao.findByUid(currentUserId.toString(), peerUid);
    return friend?.display;
  }

  void _onReadReceipt(dynamic payload, String userId) {
    final convId = payload.conversationId as String?;
    if (convId == null) return;

    // 用原子 resetUnread 替代"读 state + copyWith(unreadCount: 0) + upsert",
    // 避免读 state 才能决定 unreadCount,以及 read-modify-write 竞态。
    // 即使会话当前 unreadCount=0,执行 resetUnread 也是 no-op(原子 UPDATE
    // 影响 0 行),不会出错。
    final dao = ref.read(conversationsDaoProvider);
    dao.resetUnread(convId);
  }

  /// 删除会话（仅删除会话记录，不删好友/不退群）。
  Future<void> deleteConversation(String conversationId) async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      await repo.delete(conversationId);
      // 同步删除本地缓存 → Stream 自动推 UI
      final dao = ref.read(conversationsDaoProvider);
      await dao.deleteById(conversationId);
    } catch (_) {
      // 远端删除失败不阻塞本地清理
      final dao = ref.read(conversationsDaoProvider);
      await dao.deleteById(conversationId);
    }
  }

  /// 手动刷新（供 UI 下拉刷新/刷新按钮调用）。
  ///
  /// 不设置 Loading 状态——[RefreshIndicator] 自身已有动画反馈。
  /// 写库后由 Stream 推 UI；若数据未变则 Stream 不推、UI 维持当前 Ready 态。
  /// 返回 `true` 表示成功，`false` 表示失败（驱动 [RefreshButton] 动画）。
  Future<bool> refresh() async {
    if (_disposed) return false;
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    return _fetchFromServer(userId, isBackground: false);
  }

  // 供 ReconnectCompensationService 调用。
  // 数据已由 service 拉好,这里只**写库**(避免再调一次 RPC)。
  // Stream 推 UI 自动反映新数据。
  Future<void> onConversationsFetched(ConvListResp resp) async {
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    await _writeConversationsToDb(resp, userId);
  }

  /// **测试专用入口**:绕过 push dispatcher 直接调 [_onChatMessage]。
  ///
  /// 真实路径是 `pushEventDispatcher → onChatMessage.listen → _onChatMessage`。
  /// 测试无法伪造 push(grpcCodecProvider.fake 没真实 isolate),
  /// 直接暴露此方法模拟 push 效果。
  /// 命名为 `debug*` 前缀提示非业务调用,生产代码**禁止**使用。
  Future<void> debugOnChatMessage(ChatMessage msg) =>
      _onChatMessage(msg, ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0');

  /// 供 ReconnectCompensationService 调用的收尾通知。
  /// 当前无副作用(数据已写库),保留入口为后续补偿状态可观察性预留。
  void onCompensationComplete(CompensateState state) {
    // no-op:补偿流程的每一步已各自写库(Stream 自动推 UI),
    // 不再触发额外的 RPC 拉取以避免重复请求。
  }
}

final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
  ConversationListNotifier.new,
);
