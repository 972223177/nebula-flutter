import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:uuid/uuid.dart';

// ==========================================================================
// State
// ==========================================================================

sealed class ChatState {
  abstract final String conversationId;
}

class ChatLoading extends ChatState {
  @override final String conversationId;
  ChatLoading({required this.conversationId});
}

class ChatLoaded extends ChatState {
  @override final String conversationId;
  final List<MessageModel> messages;
  final bool hasMore;
  final bool isLoadingMore;
  final int currentUserId;
  final String? sendError;
  final String? loadMoreError;

  ChatLoaded({
    required this.conversationId,
    required this.messages,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.currentUserId = 0,
    this.sendError,
    this.loadMoreError,
  });
}

class ChatError extends ChatState {
  @override final String conversationId;
  final String message;
  ChatError({required this.conversationId, required this.message});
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
class ChatNotifier extends Notifier<ChatState> {
  ChatNotifier(this.conversationId);
  final String conversationId;
  static final _log = NebulaLogger('ChatNotifier');
  static const _uuid = Uuid();
  StreamSubscription<List<MessageModel>>? _sub;
  final List<StreamSubscription> _pushSubs = [];
  bool _disposed = false;

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  @override
  ChatState build() {
    _disposed = false;

    // 清理旧订阅
    _sub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    final dao = ref.watch(messagesDaoProvider);

    // 唯一 state 写入点:Stream 回调
    _sub = dao.watchByConversation(conversationId, userId: _userId).listen(
      (msgs) {
        if (_disposed) return;
        state = ChatLoaded(
          conversationId: conversationId,
          messages: msgs,
          currentUserId: int.tryParse(_userId) ?? 0,
        );
      },
    );

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onChatMessage.listen(_onIncomingMessage));
    _pushSubs.add(dispatcher.onDeliveryAck.listen(_onDeliveryAck));
    _pushSubs.add(dispatcher.onReadReceipt.listen(_onReadReceipt));

    ref.onDispose(() {
      _disposed = true;
      _sub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 + 恢复进程被杀时遗留的 sending 消息
    Future.microtask(() async {
      await _syncFromServer();
      await _recoverStuckMessages();
    });

    return ChatLoading(conversationId: conversationId);
  }

  // ─── 初始/分页拉取 ───

  Future<void> _syncFromServer() async {
    try {
      final repo = ref.read(messageRepositoryProvider);
      final resp = await repo.pull(
        conversationId,
        cursor: 0,
        limit: 20,
        direction: ApiMethods.pullBackward,
      ).timeout(const Duration(seconds: 10));

      final dao = ref.read(messagesDaoProvider);
      final newMsgs = resp.messages
          .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
          .toList();
      await dao.upsertBatch(newMsgs);

      // 更新 hasMore:Stream 不会自动更新这个字段,
      // 用 microtask 写入(基于当前 state 合并)
      Future.microtask(() {
        if (_disposed) return;
        final current = state;
        if (current is ChatLoaded) {
          state = ChatLoaded(
            conversationId: conversationId,
            messages: current.messages,
            hasMore: resp.hasMore,
            currentUserId: current.currentUserId,
            sendError: current.sendError,
            loadMoreError: current.loadMoreError,
          );
        }
      });
    } on UnauthorizedException {
      TokenService.route(ref);
    } catch (e) {
      if (_disposed) return;
      state = ChatError(conversationId: conversationId, message: '$e');
    }
  }

  // ─── 消息发送(乐观更新走 SSOT) ───

  Future<void> sendMessage(String content) async {
    if (content.trim().isEmpty) return;

    final localId = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    final dao = ref.read(messagesDaoProvider);

    // 1. 乐观写入(SENDING) — Stream 推 UI
    await dao.upsert(MessageModel(
      localId: localId,
      conversationId: conversationId,
      senderUid: int.tryParse(_userId) ?? 0,
      content: content,
      status: MessageStatus.sending,
      clientTs: now,
    ));

    try {
      final repo = ref.read(messageRepositoryProvider);
      final resp = await repo.send(
        conversationId: conversationId,
        content: content,
        clientMessageId: localId,
        clientTs: now,
      ).timeout(const Duration(seconds: 15));

      // 2. 同 PK 覆盖(SENT + msgId/seq) — Stream 推 UI
      // 直接用相同 localId upsert 更新,DAO 内部 insertOnConflictUpdate
      await dao.upsert(MessageModel(
        localId: localId,
        conversationId: conversationId,
        senderUid: int.tryParse(_userId) ?? 0,
        content: content,
        messageType: 'TEXT',
        status: MessageStatus.sent,
        clientTs: now,
        serverTs: resp.serverTs.toInt(),
        msgId: resp.msgId.toInt(),
        seq: resp.seq.toInt(),
      ));
    } catch (e) {
      // 3. 同 PK 覆盖(FAILED) — Stream 推 UI
      final current = await dao.findByClientId(localId);
      if (current != null) {
        await dao.upsert(current.copyWith(status: MessageStatus.failed));
      }
      // 标记 sendError(用户操作即时反馈,Stream 不直接反映)
      if (_disposed) return;
      final currentState = state;
      if (currentState is ChatLoaded) {
        state = ChatLoaded(
          conversationId: conversationId,
          messages: currentState.messages,
          hasMore: currentState.hasMore,
          isLoadingMore: currentState.isLoadingMore,
          currentUserId: currentState.currentUserId,
          sendError: e is TimeoutException ? '发送超时' : '发送失败',
          loadMoreError: currentState.loadMoreError,
        );
      }
    }
  }

  // ─── 分页加载 ───

  Future<void> loadMore() async {
    final current = state;
    if (current is! ChatLoaded || !current.hasMore || current.isLoadingMore) {
      return;
    }

    final currentUserId = int.tryParse(_userId) ?? 0;
    // 设置 isLoadingMore 标志
    state = ChatLoaded(
      conversationId: conversationId,
      messages: current.messages,
      hasMore: current.hasMore,
      isLoadingMore: true,
      currentUserId: currentUserId,
    );

    try {
      final repo = ref.read(messageRepositoryProvider);
      final earliest = current.messages.first;
      final resp = await repo.pull(
        conversationId,
        cursor: earliest.sortKey,
        limit: 20,
        direction: ApiMethods.pullBackward,
      ).timeout(const Duration(seconds: 10));

      final dao = ref.read(messagesDaoProvider);
      final newMsgs = resp.messages
          .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
          .toList();
      // 批量 upsert,Stream 推 UI
      await dao.upsertBatch(newMsgs);

      // 合并 hasMore
      if (_disposed) return;
      final afterState = state;
      if (afterState is ChatLoaded) {
        state = ChatLoaded(
          conversationId: conversationId,
          messages: afterState.messages,
          hasMore: resp.hasMore,
          isLoadingMore: false,
          currentUserId: afterState.currentUserId,
        );
      }
    } catch (e) {
      if (_disposed) return;
      state = ChatLoaded(
        conversationId: conversationId,
        messages: current.messages,
        hasMore: current.hasMore,
        currentUserId: currentUserId,
        loadMoreError: e is TimeoutException ? '加载超时' : '加载失败',
      );
      _log.warning('分页加载失败: $e');
    }
  }

  // ─── Push 事件处理 — 全部走 dao.upsert,Stream 推 UI ───

  Future<void> _onIncomingMessage(ChatMessage msg) async {
    if (msg.conversationId != conversationId) return;
    final dao = ref.read(messagesDaoProvider);
    // 重复检查:服务端推送可能与自己刚发的重复(msgId 匹配)
    final current = state;
    if (current is ChatLoaded) {
      final msgId = msg.msgId.toInt();
      if (current.messages.any((m) => m.msgId == msgId)) return;
    }

    final model =
        MessageModel.fromProto(msg, status: MessageStatus.delivered);
    await dao.upsert(model);
  }

  Future<void> _onDeliveryAck(dynamic ack) async {
    if (ack.conversationId != conversationId) return;
    final dao = ref.read(messagesDaoProvider);
    final msgId = ack.msgId.toInt();
    // 找到对应消息(通过 msgId 匹配)
    final current = state;
    if (current is ChatLoaded) {
      for (final m in current.messages) {
        if (m.msgId == msgId) {
          await dao.upsert(m.copyWith(status: MessageStatus.delivered));
          break;
        }
      }
    }
  }

  Future<void> _recoverStuckMessages() async {
    final dao = ref.read(messagesDaoProvider);
    final stuck = await dao.findByConversationAndStatus(
      conversationId,
      status: MessageStatus.sending,
    );
    if (stuck.isEmpty) return;
    _log.info('恢复 ${stuck.length} 条进程中断的 sending 消息为 failed');
    for (final msg in stuck) {
      await dao.upsert(msg.copyWith(status: MessageStatus.failed));
    }
  }

  /// 重试发送失败/中断的消息。
  Future<void> retryMessage(String localId) async {
    final dao = ref.read(messagesDaoProvider);
    final msg = await dao.findByClientId(localId);
    if (msg == null || msg.conversationId != conversationId) return;

    // 恢复为 sending
    await dao.upsert(msg.copyWith(status: MessageStatus.sending));
    await _sendModel(msg);
  }

  Future<void> _sendModel(MessageModel model) async {
    final dao = ref.read(messagesDaoProvider);
    try {
      final repo = ref.read(messageRepositoryProvider);
      final resp = await repo.send(
        conversationId: model.conversationId,
        content: model.content,
        clientMessageId: model.localId,
        clientTs: model.clientTs,
      ).timeout(const Duration(seconds: 15));

      await dao.upsert(MessageModel(
        localId: model.localId,
        conversationId: model.conversationId,
        senderUid: model.senderUid,
        content: model.content,
        messageType: model.messageType,
        status: MessageStatus.sent,
        clientTs: model.clientTs,
        serverTs: resp.serverTs.toInt(),
        msgId: resp.msgId.toInt(),
        seq: resp.seq.toInt(),
      ));
    } catch (e) {
      final current = await dao.findByClientId(model.localId);
      if (current != null) {
        await dao.upsert(current.copyWith(status: MessageStatus.failed));
      }
      if (_disposed) return;
      final currentState = state;
      if (currentState is ChatLoaded) {
        state = ChatLoaded(
          conversationId: conversationId,
          messages: currentState.messages,
          hasMore: currentState.hasMore,
          isLoadingMore: currentState.isLoadingMore,
          currentUserId: currentState.currentUserId,
          sendError: e is TimeoutException ? '发送超时' : '发送失败',
          loadMoreError: currentState.loadMoreError,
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
  void onMessagesPulled(PullMessagesResp resp) => _syncFromServer();
}

final chatNotifierProvider =
    NotifierProvider.family<ChatNotifier, ChatState, String>(ChatNotifier.new);
