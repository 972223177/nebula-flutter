import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/conversation_touchpoint.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';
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
  static final _log = NebulaLogger('ChatNotifier');
  static const _uuid = Uuid();
  StreamSubscription<List<MessageModel>>? _sub;
  final List<StreamSubscription> _pushSubs = [];
  /// state 未就绪时到达的 DELIVERY_ACK msgId，等 ChatLoaded 后回放。
  final List<int> _pendingAcks = [];

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  /// 从 ContactNotifier 解析 peer 显示名，无好友关系则回退到 conversationId。
  String _computeDisplayTitle() {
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
          state = prev.copyWith(messages: msgs);
        } else {
          state = ChatLoaded(
            conversationId: conversationId,
            messages: msgs,
            displayTitle: title,
            currentUserId: int.tryParse(_userId) ?? 0,
          );
          // state 首次变为 ChatLoaded：回放缓存的 pending acks
          _flushPendingAcks(msgs);
        }
      },
    );

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onDeliveryAck.listen(_onDeliveryAck));
    _pushSubs.add(dispatcher.onReadReceipt.listen(_onReadReceipt));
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

    // 预先捕获 notifier 引用（ref.onDispose 内不允许 ref.read）
    final convListNotifier = ref.read(conversationListProvider.notifier);
    final registry = ref.read(activeChatRegistryProvider.notifier);

    // 注册为活跃会话（延迟执行，避免 scopedBuild 期间修改其他 provider）
    Future.microtask(() => registry.register(conversationId));

    ref.onDispose(() {
      // 离开会话：注销活跃会话（延迟至 microtask，ref.onDispose 内禁止修改其他 provider）
      Future.microtask(() => registry.unregister(conversationId));
      convListNotifier.reportRead(conversationId);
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
      convListNotifier.reportRead(conversationId);
    });

    return ChatLoading(conversationId: conversationId, displayTitle: title);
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
    } on UnauthorizedException {
      TokenService.route(ref);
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
    await _touchConversation(
      preview: content,
      timestamp: now,
    );
    if (token.isCancelled) return;
    // 3. 委托 _sendModel 处理发送+结果写入(与 retryMessage 共用)
    await _sendModel(model, token);
  }

  /// 通知会话列表刷新元数据(走 [ConversationTouchpoint])。
  ///
  /// 调用时机:本会话有"消息落地"时 —— 自己发送(sendMessage 入口)
  /// 或收到 push([_onIncomingMessage] 写库后)。未读计数交由
  /// [ActiveChatRegistry] 在 ConversationListNotifier._onChatMessage
  /// 中决定,本方法**只**更新预览/时间戳。
  Future<void> _touchConversation({
    required String preview,
    required int timestamp,
  }) async {
    try {
      await ref.read(conversationTouchpointProvider).onMessageLanded(
            conversationId: conversationId,
            preview: preview,
            timestamp: timestamp,
          );
    } catch (e) {
      _log.warning('通知会话元数据更新失败: $e');
    }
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
      final earliest = current.messages.first;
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

  Future<void> _onDeliveryAck(dynamic ack) async {
    if (ack.conversationId != conversationId) return;
    final msgId = ack.msgId.toInt();
    final current = state;
    if (current is! ChatLoaded) {
      // state 尚未就绪（冷启动），缓存到 _pendingAcks 等 Stream 回放
      _pendingAcks.add(msgId);
      return;
    }
    final dao = ref.read(messagesDaoProvider);
    for (final m in current.messages) {
      if (m.msgId == msgId) {
        await dao.upsert(m.copyWith(status: MessageStatus.delivered));
        break;
      }
    }
  }

  /// 回放缓存的 DELIVERY_ACK（state 首次变为 ChatLoaded 时调用）。
  void _flushPendingAcks(List<MessageModel> messages) {
    if (_pendingAcks.isEmpty) return;
    final dao = ref.read(messagesDaoProvider);
    final pending = List<int>.from(_pendingAcks);
    _pendingAcks.clear();
    for (final msgId in pending) {
      for (final m in messages) {
        if (m.msgId == msgId) {
          dao.upsert(m.copyWith(status: MessageStatus.delivered));
          break;
        }
      }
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
    // 发送路径由调用方持有的 token 控制：sendMessage 走 scopedBuild 入口的 token，
    // retryMessage 走 cancelToken 字段（用户主动重试，按当前作用域 token 取消）。
    final dao = ref.read(messagesDaoProvider);
    try {
      final repo = ref.read(messageRepositoryProvider);

      // targetUid 仅用于服务端创建/恢复会话；已有会话不需要，省略可减少带宽
      int? targetUid;
      final convDao = ref.read(conversationsDaoProvider);
      final existingConv = await convDao.findById(model.conversationId);
      if (existingConv == null) {
        final myUid = int.tryParse(_userId) ?? 0;
        targetUid = ConversationIdUtils.extractPeerUid(
          model.conversationId, myUid,
        );
      }

      final sentAt = DateTime.now().millisecondsSinceEpoch;
      final resp = await repo.send(
        conversationId: model.conversationId,
        content: model.content,
        clientMessageId: model.localId,
        clientTs: model.clientTs,
        targetUid: targetUid,
        cancelToken: token,
      ).timeout(const Duration(seconds: 15));
      final receivedAt = DateTime.now().millisecondsSinceEpoch;

      // chat/send 响应含 serverTs，借机校准时钟（不增加额外网络请求）
      if (resp.hasServerTs()) {
        serverClock.recordServerNow(
          resp.serverTs.toInt(),
          sentAtClientMs: sentAt,
          receivedAtClientMs: receivedAt,
        );
      }

      if (token.isCancelled) return;

      // 服务端可能返回实际 conversationId（懒加载场景）
      final actualConvId = resp.hasConversationId() ? resp.conversationId : model.conversationId;

      await dao.upsert(MessageModel(
        localId: model.localId,
        conversationId: actualConvId,
        senderUid: model.senderUid,
        content: model.content,
        messageType: model.messageType,
        status: MessageStatus.sent,
        clientTs: model.clientTs,
        serverTs: resp.serverTs.toInt(),
        msgId: resp.msgId.toInt(),
        seq: resp.seq.toInt(),
      ));

      // 懒加载：服务端新建/恢复了会话，写入本地会话表
      if (resp.hasConversation()) {
        final convDao = ref.read(conversationsDaoProvider);
        final userId = int.tryParse(_userId) ?? 0;
        var conv = ConversationModel.fromProto(
          resp.conversation,
          userId: userId,
        );

        // 服务端可能未带 name：保留 DB 中已有的显示名，避免覆盖为 conversationId（含 uid）
        if (conv.name == null || conv.name!.isEmpty) {
          final existing = await convDao.findById(actualConvId);
          if (existing != null && existing.name != null && existing.name!.isNotEmpty) {
            conv = conv.copyWith(name: existing.name);
          }
        }

        await convDao.upsert(conv);
        _log.info('会话已创建/恢复: $actualConvId');

        // 未命名私聊：通过 user/batchGet 查询对方显示名
        if ((conv.name == null || conv.name!.isEmpty) &&
            conv.type == 'single') {
          final peerUid = ConversationIdUtils.extractPeerUid(actualConvId, userId);
          if (peerUid != null) {
            try {
              final codec = ref.read(grpcCodecProvider);
              final batchResp = await codec.sendRequest(
                method: ApiMethods.userBatchGet,
                request: BatchIdRequest(uids: [Int64(peerUid)]),
                fromBuffer: BatchGetUserResp.fromBuffer,
                cancelToken: token,
              );
              if (!token.isCancelled && batchResp.users.isNotEmpty) {
                final peer = batchResp.users.first;
                if (peer.displayName.isNotEmpty) {
                  await convDao.upsert(
                    conv.copyWith(name: peer.displayName),
                  );
                  _log.info('会话名称已更新: $actualConvId -> ${peer.displayName}');
                }
              }
            } catch (e) {
              _log.warning('查询用户信息失败: $e');
            }
          }
        }
      }
    } catch (e) {
      if (!token.isCancelled) {
        final current = await dao.findByClientId(model.localId);
        if (current != null) {
          await dao.upsert(current.copyWith(status: MessageStatus.failed));
        }
      }
      if (token.isCancelled) return;
      final currentState = state;
      if (currentState is ChatLoaded) {
        state = currentState.copyWith(
          sendError: e is TimeoutException ? '发送超时' : '发送失败',
        );
      }
    }
  }

  Future<void> _onReadReceipt(dynamic receipt) async {
    if (receipt.conversationId != conversationId) return;
    final dao = ref.read(messagesDaoProvider);
    final msgId = receipt.msgId.toInt();
    final current = state;
    if (current is ChatLoaded) {
      for (final m in current.messages) {
        if (m.msgId == msgId) {
          await dao.upsert(m.copyWith(status: MessageStatus.read));
          break;
        }
      }
    }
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
