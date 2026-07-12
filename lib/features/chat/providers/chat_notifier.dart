import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/features/chat/providers/chat_message_sender.dart';
import 'package:nebula_flutter/features/chat/providers/chat_push_handler.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/core/utils/list_content_equality.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:uuid/uuid.dart';

// ==========================================================================
// State
// ==========================================================================

sealed class ChatState {
  abstract final String conversationId;
  abstract final String displayTitle;
}

class ChatLoading extends ChatState {
  @override final String conversationId;
  @override final String displayTitle;
  ChatLoading({required this.conversationId, required this.displayTitle});
}

class ChatLoaded extends ChatState {
  @override final String conversationId;
  @override final String displayTitle;
  final List<MessageModel> messages;
  final bool hasMore;
  final bool isLoadingMore;
  final int currentUserId;
  final String? sendError;
  final String? loadMoreError;
  final bool isDissolved;

  ChatLoaded({
    required this.conversationId,
    required this.messages,
    required this.displayTitle,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.currentUserId = 0,
    this.sendError,
    this.loadMoreError,
    this.isDissolved = false,
  });

  ChatLoaded copyWith({
    List<MessageModel>? messages,
    bool? hasMore,
    bool? isLoadingMore,
    int? currentUserId,
    String? sendError,
    String? loadMoreError,
    bool? isDissolved,
    String? displayTitle,
  }) {
    return ChatLoaded(
      conversationId: conversationId,
      messages: messages ?? this.messages,
      displayTitle: displayTitle ?? this.displayTitle,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      currentUserId: currentUserId ?? this.currentUserId,
      sendError: sendError ?? this.sendError,
      loadMoreError: loadMoreError ?? this.loadMoreError,
      isDissolved: isDissolved ?? this.isDissolved,
    );
  }
}

class ChatError extends ChatState {
  @override final String conversationId;
  @override final String displayTitle;
  final String message;
  ChatError({required this.conversationId, required this.displayTitle, required this.message});
}

// 消息渲染相关字段判等(供 listContentEqualsAsync 跨 isolate 比较用)。
///
/// 仅比对影响渲染的字段(localId/msgId/senderUid/content/messageType/status/
/// sortKey),比全字段 [listEquals] 更贴合"是否需重建"语义。必须是顶层函数
/// 才能跨 isolate 发送(Drift 每次 emit 产出全新 [MessageModel] 实例,故不能
/// 依赖元素 identity 比较)。
bool _messageContentEquals(MessageModel a, MessageModel b) {
  return a.localId == b.localId &&
      a.msgId == b.msgId &&
      a.senderUid == b.senderUid &&
      a.content == b.content &&
      a.messageType == b.messageType &&
      a.status == b.status &&
      a.sortKey == b.sortKey;
}

// ==========================================================================
// Notifier — SSOT 写法
// ==========================================================================
//
// 铁律:
// 1. build() 中**只**订阅 dao.watchByConversation(convId, userId) Stream
// 2. sendMessage 走 dao.upsert 同 PK 覆盖(sending → sent/failed)
// 3. push 事件不再手动 _appendMessage,改 dao.upsert(Stream 推 UI)
// 4. loadMore 用 dao.upsertBatch 批量写
class ChatNotifier extends Notifier<ChatState> with CancelScope<ChatState> {
  ChatNotifier(this.conversationId);
  final String conversationId;
  static final _log = const NebulaLogger('ChatNotifier');
  static const _uuid = Uuid();
  StreamSubscription<List<MessageModel>>? _sub;
  /// 比对请求的单调序号:丢弃过期异步比对结果,避免乱序 emit 覆盖最新 state。
  int _emitSeq = 0;
  final List<StreamSubscription> _pushSubs = [];
  /// state 未就绪时到达的 DELIVERY_ACK msgId，等 ChatLoaded 后回放。
  final List<int> _pendingAcks = [];
  late final _pushHandler = ChatPushHandler(
    conversationId: conversationId,
    ref: ref,
    pendingAcks: _pendingAcks,
  );
  late final _sender = ChatMessageSender(
    conversationId: conversationId,
    userId: _userId,
    ref: ref,
    log: _log,
  );

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  /// 从 ContactNotifier 解析 peer 显示名（私聊）；群聊从 conversations 表取 name。
  String _computeDisplayTitle() {
    // 群聊：conversationId 是 UUID 格式，无法 extractPeerUid
    if (ConversationIdUtils.isGroup(conversationId)) {
      return _lookupGroupName();
    }
    // 私聊：从好友列表查 peer 显示名
    final contact = ref.read(contactNotifierProvider);
    if (contact is! ContactLoaded) return conversationId;
    final myUid = int.tryParse(_userId) ?? 0;
    final peer = ConversationIdUtils.extractPeerUid(conversationId, myUid);
    if (peer == null) return conversationId;
    for (final f in contact.friends) {
      if (f.uid == peer) return f.display;
    }
    return conversationId;
  }

  /// 从 conversationListProvider 内存中查群名称，回退到空字符串（后续 DB 异步补）。
  String _lookupGroupName() {
    final convList = ref.read(conversationListProvider);
    if (convList is ConvListLoaded) {
      for (final conv in convList.conversations) {
        if (conv.conversationId == conversationId &&
            conv.displayName.isNotEmpty &&
            conv.displayName != conversationId) {
          return conv.displayName;
        }
      }
    }
    return '群聊';
  }

  @override
  ChatState scopedBuild() {
    // 闭包捕获本轮 build 的 token，避开 build 重建时字段被替换导致
    // 旧 stream/microtask 误读新 token 跳过 cancel 守卫。
    final token = cancelToken;

    // 同步计算标题，所有状态立即可用，无需等待异步数据
    final title = _computeDisplayTitle();

    // 清理旧订阅
    _sub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    final dao = ref.watch(messagesDaoProvider);

    // 唯一 state 写入点:Stream 回调
    // 若已有 ChatLoaded（后续 push），用 copyWith 保留 hasMore/isLoadingMore 等字段。
    _sub = dao.watchByConversation(conversationId, userId: _userId).listen(
      (msgs) {
        if (token.isCancelled) return;
        final prev = state;
        if (prev is ChatLoaded) {
          // B1 短路:Drift 的 watch 在 messages 表任意行变更时都会对本会话查询重发,
          // 其他会话写库会导致本会话收到"内容未变"的新列表。逐元素比对放到后台
          // isolate(长列表不在主 isolate 做 O(n) 比较),内容相等则跳过 state=,
          // 避免无关推送造成的整树 build 重入(单条消息不应触发整列表重建)。
          _maybeUpdateMessages(prev, msgs, token);
        } else {
          state = ChatLoaded(
            conversationId: conversationId,
            messages: msgs,
            displayTitle: title,
            currentUserId: int.tryParse(_userId) ?? 0,
          );
          // state 首次变为 ChatLoaded：回放缓存的 pending acks
          _pushHandler.flushPendingAcks(msgs);
        }
      },
    );

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onDeliveryAck.listen((ack) {
      final s = state;
      _pushHandler.onDeliveryAck(ack, s, isLoaded: s is ChatLoaded);
    }));
    _pushSubs.add(dispatcher.onReadReceipt.listen((receipt) {
      final s = state;
      if (s is ChatLoaded) {
        _pushHandler.onReadReceipt(receipt, s.messages);
      }
    }));
    _pushSubs.add(dispatcher.onGroupDissolved.listen((payload) {
      if (payload.conversationId != conversationId) return;
      final current = state;
      if (current is ChatLoaded) {
        state = current.copyWith(isDissolved: true);
      }
    }));

    // 好友改名时同步更新 displayTitle（reactive）
    ref.listen(contactNotifierProvider, (prev, next) {
      final current = state;
      if (current is ChatLoaded) {
        state = current.copyWith(displayTitle: _computeDisplayTitle());
      }
    });
    // 群聊：conversationList 加载完成后同步更新标题（ChatPage 可能比列表先渲染）
    if (ConversationIdUtils.isGroup(conversationId)) {
      ref.listen(conversationListProvider, (prev, next) {
        final current = state;
        if (current is ChatLoaded) {
          final newTitle = _lookupGroupName();
          if (newTitle != current.displayTitle) {
            state = current.copyWith(displayTitle: newTitle);
          }
        }
      });
    }

    // 绑定 push handler 的写库回调（需在 _writeMessagesToDb 可用后）
    _pushHandler.writeMessagesToDb = _writeMessagesToDb;

    // 捕获 notifier 引用：ref.onDispose 内不允许 ref.read，故在此处捕获。
    // 这两个 provider 为全局非 autoDispose，会话期间不会因依赖变化而重建，
    // 因此捕获的实例在 ChatNotifier 生命周期内（含 onDispose）始终有效。
    final convListNotifier = ref.read(conversationListProvider.notifier);
    final registry = ref.read(activeChatRegistryProvider.notifier);

    // 注册为活跃会话：延迟到 microtask 执行（Riverpod 3 禁止在 build 初始化
    // 阶段修改其他 provider）。用 ref.read 实时取当前 notifier 以避免 provider
    // 重建后 stale；try/catch 兜底极快退出会话导致 container 已释放的场景。
    Future.microtask(() {
      try {
        ref.read(activeChatRegistryProvider.notifier).register(conversationId);
      } catch (_) {
        // container 已释放，跳过注册（无副作用）
      }
    });

    ref.onDispose(() {
      // 离开会话：注销活跃会话 + 上报已读水位（延迟至 microtask，
      // ref.onDispose 内禁止同步修改其他 provider，且 microtask 在全局
      // provider 仍挂载时触发——生产环境 app 容器常驻，故总能成功执行）。
      Future.microtask(() {
        registry.unregister(conversationId);
        convListNotifier.reportRead(conversationId);
      });
      _sub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
      _pendingAcks.clear();
    });

    // 初始拉取 + 恢复进程被杀时遗留的 sending 消息 + 清除未读 + 上报已读水位
    // 用 Future（事件队列）而非 microtask：避免与 Drift Stream 回调
    // 竞争同帧队列，导致 _syncFromServer 读到的 state 仍是 ChatLoading。
    Future(() async {
      if (token.isCancelled) return;
      await _syncFromServer(token);
      if (token.isCancelled) return;
      await _recoverStuckMessages(token);
      if (token.isCancelled) return;
      await _clearConversationUnread();
      if (token.isCancelled) return;
      // 进入会话：委派 ConversationListNotifier（全局生命周期）上报最新已读水位。
      // 守卫：极快退出会话（container 已释放）时跳过，避免访问已卸载的 notifier。
      if (token.isCancelled) return;
      convListNotifier.reportRead(conversationId);
    });

    return ChatLoading(conversationId: conversationId, displayTitle: title);
  }

  /// 后台比对 [msgs] 与 [prev.messages],仅内容不同才 copyWith 更新 state(B1)。
  ///
  /// 逐元素比对经 [listContentEqualsAsync] 落到后台 isolate,长列表不阻塞主
  /// 线程;用单调 [_emitSeq] 丢弃过期异步结果,避免乱序 emit 覆盖最新 state。
  ///
  /// 注意:比对用的旧列表在 emit 时捕获([prev.messages]),但写回时基于**当前**
  /// state 的 hasMore/isLoadingMore 等字段 copyWith,避免异步返回后用过期
  /// [prev] 覆盖同期由 loadMore/_writeMessagesToDb 设置的这些字段。
  void _maybeUpdateMessages(
    ChatLoaded prev,
    List<MessageModel> msgs,
    CancelToken token,
  ) {
    final seq = ++_emitSeq;
    final oldMessages = prev.messages;
    Future(() async {
      final same = await listContentEqualsAsync(
        oldMessages,
        msgs,
        equals: _messageContentEquals,
      );
      if (token.isCancelled || seq != _emitSeq) return;
      if (same) return; // 内容未变 → 短路,跳过 state=
      final current = state;
      if (current is ChatLoaded) {
        state = current.copyWith(messages: msgs);
      }
    });
  }

  // ─── 初始/分页拉取 ───

  Future<void> _syncFromServer(CancelToken token) async {
    try {
      final repo = ref.read(messageRepositoryProvider);
      final resp = await repo.pull(
        conversationId,
        cursor: 0,
        limit: 20,
        direction: ApiMethods.pullBackward,
        cancelToken: token,
      ).timeout(const Duration(seconds: 10));

      if (token.isCancelled) return;
      await _writeMessagesToDb(resp);
    } catch (e) {
      if (token.isCancelled) return;
      final prev = state;
      state = ChatError(
        conversationId: conversationId,
        displayTitle: prev.displayTitle,
        message: '$e',
      );
    }
  }

  /// 把 `PullMessagesResp` 写库并同步 `hasMore` 字段(Stream 自动推 messages)。
  ///
  /// `_syncFromServer` 与 `onMessagesPulled` 共用——前者先 RPC 再调此,
  /// 后者直接传入补偿流程已拉到的数据。
  Future<void> _writeMessagesToDb(PullMessagesResp resp) async {
    final dao = ref.read(messagesDaoProvider);
    final newMsgs = resp.messages
        .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
        .toList();
    await dao.upsertBatch(newMsgs);

    // 更新 hasMore:Stream 不会自动更新这个字段,
    // 用 Future（事件队列）确保 Drift Stream 回调先设 ChatLoaded，再补 hasMore。
    Future(() {
      if (cancelToken.isCancelled) return;
      final current = state;
      if (current is ChatLoaded) {
        state = current.copyWith(hasMore: resp.hasMore);
      }
    });
  }

  // ─── 消息发送(乐观更新走 SSOT) ───

  Future<void> sendMessage(String content) async {
    if (content.trim().isEmpty) return;
    // 捕获调用瞬间的 token：避免 build 重建后字段被替换，
    // 旧 sendMessage 链继续用新 token 跳过 cancel 守卫。
    final token = cancelToken;
    if (token.isCancelled) return;

    final localId = _uuid.v4();
    // 用 serverClock 校准时间:乐观消息时间戳用于"今天/昨天"UI 展示
    // 和排序兜位(serverTs 未到时),客户端时间错会显示异常。
    final now = serverClock.nowMs();
    final dao = ref.read(messagesDaoProvider);

    final model = MessageModel(
      localId: localId,
      conversationId: conversationId,
      senderUid: int.tryParse(_userId) ?? 0,
      content: content,
      messageType: 'TEXT',
      status: MessageStatus.sending,
      clientTs: now,
    );

    // 1. 乐观写入(SENDING) — Stream 推 UI
    await dao.upsert(model);
    if (token.isCancelled) return;
    // 2. 通知会话列表:刷新"最后一条消息预览",避免退出 chat 页面后
    // 会话列表还显示旧的预览。这是 sendMessage 路径**唯一**触达
    // ConversationListNotifier 的入口(没有 push 事件会到达)。
    await _sender.touchConversation(
      preview: content,
      timestamp: now,
    );
    if (token.isCancelled) return;
    // 3. 委托 ChatMessageSender 处理发送+结果写入(与 retryMessage 共用)
    await _sendModel(model, token);
  }

  /// 进入聊天页后将该会话未读数清零。
  Future<void> _clearConversationUnread() async {
    try {
      final dao = ref.read(conversationsDaoProvider);
      await dao.markRead(conversationId);
    } catch (e) {
      _log.debug('清除会话未读失败: $e');
    }
  }

  // ─── 分页加载 ───

  Future<void> loadMore() async {
    final token = cancelToken;
    final current = state;
    if (current is! ChatLoaded || !current.hasMore || current.isLoadingMore) {
      return;
    }

    // 设置 isLoadingMore 标志
    state = current.copyWith(isLoadingMore: true);

    try {
      final repo = ref.read(messageRepositoryProvider);
      // 以**最旧**消息为 cursor 向后拉历史。DAO 返回 sortKey DESC，
      // messages[0] 为最新、messages.last 为最旧，必须用 last 而非 first，
      // 否则 cursor 取到最新消息会重复拉取当前窗口。
      final earliest = current.messages.last;
      final resp = await repo.pull(
        conversationId,
        cursor: earliest.sortKey,
        limit: 20,
        direction: ApiMethods.pullBackward,
        cancelToken: token,
      ).timeout(const Duration(seconds: 10));

      if (token.isCancelled) return;
      final dao = ref.read(messagesDaoProvider);
      final newMsgs = resp.messages
          .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
          .toList();
      // 批量 upsert,Stream 推 UI
      await dao.upsertBatch(newMsgs);

      // 合并 hasMore
      if (token.isCancelled) return;
      final afterState = state;
      if (afterState is ChatLoaded) {
        state = afterState.copyWith(hasMore: resp.hasMore, isLoadingMore: false);
      }
    } catch (e) {
      if (token.isCancelled) return;
      state = current.copyWith(
        isLoadingMore: false,
        loadMoreError: e is TimeoutException ? '加载超时' : '加载失败',
      );
      _log.warning('分页加载失败: $e');
    }
  }

  Future<void> _recoverStuckMessages(CancelToken token) async {
    if (token.isCancelled) return;
    final dao = ref.read(messagesDaoProvider);
    final stuck = await dao.findByConversationAndStatus(
      conversationId,
      status: MessageStatus.sending,
    );
    if (stuck.isEmpty) return;
    if (token.isCancelled) return;
    _log.info('恢复 ${stuck.length} 条进程中断的 sending 消息为 failed');
    for (final msg in stuck) {
      if (token.isCancelled) return;
      await dao.upsert(msg.copyWith(status: MessageStatus.failed));
    }
  }

  /// 重试发送失败/中断的消息。
  Future<void> retryMessage(String localId) async {
    final token = cancelToken;
    final dao = ref.read(messagesDaoProvider);
    final msg = await dao.findByClientId(localId);
    if (msg == null || msg.conversationId != conversationId) return;
    if (token.isCancelled) return;

    // 更新时间戳到当前时刻，重置为 sending
    final now = serverClock.nowMs();
    await dao.upsert(msg.copyWith(status: MessageStatus.sending, clientTs: now));
    if (token.isCancelled) return;
    await _sendModel(msg.copyWith(status: MessageStatus.sending, clientTs: now), token);
  }

  Future<void> _sendModel(MessageModel model, CancelToken token) async {
    // 清除上一次发送错误，避免失败后永久残留、切走再回来重复弹通知。
    final current = state;
    if (current is ChatLoaded) {
      state = current.copyWith(sendError: null);
    }
    await _sender.sendModel(
      model,
      token,
      findByClientId: (localId) async {
        final dao = ref.read(messagesDaoProvider);
        return dao.findByClientId(localId);
      },
      upsert: (m) async {
        final dao = ref.read(messagesDaoProvider);
        await dao.upsert(m);
      },
      onError: (error) {
        final currentState = state;
        if (currentState is ChatLoaded) {
          state = currentState.copyWith(sendError: error);
        }
      },
      findConvById: (convId) async {
        final dao = ref.read(conversationsDaoProvider);
        return dao.findById(convId);
      },
      upsertConv: (conv) async {
        final dao = ref.read(conversationsDaoProvider);
        await dao.upsert(conv);
      },
    );
  }

  // 供 ReconnectCompensationService 调用
  /// 供 ReconnectCompensationService 调用。
  /// 数据已由 service 拉好,这里只**写库**(避免再调一次 RPC)。
  Future<void> onMessagesPulled(PullMessagesResp resp) =>
      _writeMessagesToDb(resp);
}

final chatNotifierProvider =
    NotifierProvider.autoDispose.family<ChatNotifier, ChatState, String>(
        ChatNotifier.new);
