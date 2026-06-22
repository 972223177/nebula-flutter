import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/local/hive_service.dart';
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
// Notifier
// ==========================================================================

class ChatNotifier extends Notifier<ChatState> {
  ChatNotifier(this.conversationId);
  final String conversationId;
  static final _log = NebulaLogger('ChatNotifier');
  static const _uuid = Uuid();
  final List<StreamSubscription> _subscriptions = [];
  bool _initialized = false;

  @override
  ChatState build() {
    if (_initialized) return state;
    _initialized = true;

    final dispatcher = ref.read(pushEventDispatcherProvider);

    _subscriptions.add(dispatcher.onChatMessage.listen(_onIncomingMessage));
    _subscriptions.add(dispatcher.onDeliveryAck.listen(_onDeliveryAck));
    _subscriptions.add(dispatcher.onReadReceipt.listen(_onReadReceipt));

    ref.onDispose(() {
      for (final sub in _subscriptions) sub.cancel();
    });

    _loadFromCache();
    Future.microtask(() => _syncFromServer());

    return ChatLoading(conversationId: conversationId);
  }

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  String get _boxName => 'messages_${_userId}_$conversationId';

  // ─── 数据加载 ───

  void _loadFromCache() async {
    try {
      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);
      final msgs = box.values
          .map((json) => MessageModel.fromJson(json as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
      state = ChatLoaded(
        conversationId: conversationId,
        messages: msgs,
        currentUserId: int.tryParse(_userId) ?? 0,
      );
    } catch (e) {
      _log.warning('加载消息缓存失败: $e');
    }
  }

  Future<void> _syncFromServer() async {
    try {
      final repo = ref.read(messageRepositoryProvider);
      final resp = await repo.pull(
        conversationId,
        cursor: 0,
        limit: 20,
        direction: ApiMethods.pullBackward,
      ).timeout(const Duration(seconds: 10));
      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);

      final newMsgs = resp.messages
          .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
          .toList();

      for (final m in newMsgs) {
        await box.put(m.hiveKey, m.toJson());
      }

      final current = state;
      final existing =
          current is ChatLoaded ? current.messages : <MessageModel>[];
      final all = [...existing, ...newMsgs]
        ..sort((a, b) => a.sortKey.compareTo(b.sortKey));

      state = ChatLoaded(
        conversationId: conversationId,
        messages: all,
        hasMore: resp.hasMore,
        currentUserId: int.tryParse(_userId) ?? 0,
      );
    } catch (e) {
      state = ChatError(conversationId: conversationId, message: '$e');
    }
  }

  // ─── 消息发送 ───

  Future<void> sendMessage(String content) async {
    if (content.trim().isEmpty) return;

    final localId = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;

    final message = MessageModel(
      localId: localId,
      conversationId: conversationId,
      senderUid: int.tryParse(_userId) ?? 0,
      content: content,
      status: MessageStatus.sending,
      clientTs: now,
    );

    await _hivePutMessage(message);
    _appendMessage(message);

    try {
      final repo = ref.read(messageRepositoryProvider);
      final resp = await repo.send(
        conversationId: conversationId,
        content: content,
        clientMessageId: localId,
        clientTs: now,
      ).timeout(const Duration(seconds: 15));

      final updated = message.copyWith(
        status: MessageStatus.sent,
        msgId: resp.msgId.toInt(),
        serverTs: resp.serverTs.toInt(),
        seq: resp.seq.toInt(),
      );
      await _hiveReplaceKey(updated);

      // 发送成功后清除 sendError
      final current = state;
      if (current is ChatLoaded) {
        _replaceMessageAndClearError(updated);
      } else {
        _replaceMessage(updated);
      }
    } catch (e) {
      final errMsg = e is TimeoutException ? '发送超时' : '发送失败';
      final failed = message.copyWith(status: MessageStatus.failed);
      await _hivePutMessage(failed);
      _replaceMessageWithError(failed, errMsg);
    }
  }

  void _replaceMessageAndClearError(MessageModel msg) {
    final current = state;
    if (current is! ChatLoaded) return;
    final updated = current.messages
        .map((m) => m.localId == msg.localId ? msg : m)
        .toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    state = ChatLoaded(
      conversationId: conversationId,
      messages: updated,
      hasMore: current.hasMore,
      currentUserId: current.currentUserId,
      sendError: null,
      loadMoreError: current.loadMoreError,
    );
  }

  void _replaceMessageWithError(MessageModel msg, String error) {
    final current = state;
    if (current is! ChatLoaded) return;
    final updated = current.messages
        .map((m) => m.localId == msg.localId ? msg : m)
        .toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    state = ChatLoaded(
      conversationId: conversationId,
      messages: updated,
      hasMore: current.hasMore,
      currentUserId: current.currentUserId,
      sendError: error,
      loadMoreError: current.loadMoreError,
    );
  }

  // ─── Push 事件处理 ───

  void _onIncomingMessage(ChatMessage msg) {
    if (msg.conversationId != conversationId) return;
    final current = state;
    if (current is ChatLoaded) {
      final exists = current.messages.any(
        (m) => m.msgId == msg.msgId.toInt(),
      );
      if (exists) return;
    }
    final model = MessageModel.fromProto(msg, status: MessageStatus.delivered);
    _hivePutMessage(model);
    _appendMessage(model);
  }

  void _onDeliveryAck(dynamic ack) {
    if (ack.conversationId != conversationId) return;
    _updateMessageStatus(ack.msgId.toInt(), MessageStatus.delivered);
  }

  void _onReadReceipt(dynamic receipt) {
    if (receipt.conversationId != conversationId) return;
    _updateMessageStatus(receipt.msgId.toInt(), MessageStatus.read);
  }

  // ─── 分页加载 ───

  Future<void> loadMore() async {
    final current = state;
    if (current is! ChatLoaded || !current.hasMore || current.isLoadingMore) {
      return;
    }

    final currentUserId = int.tryParse(_userId) ?? 0;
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

      final newMsgs = resp.messages
          .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
          .where((m) => !_existsInState(m))
          .toList();

      for (final m in newMsgs) await _hivePutMessage(m);

      final all = [...newMsgs, ...current.messages]
        ..sort((a, b) => a.sortKey.compareTo(b.sortKey));

      state = ChatLoaded(
        conversationId: conversationId,
        messages: all,
        hasMore: resp.hasMore,
        currentUserId: currentUserId,
      );
    } catch (e) {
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

  // ─── 辅助方法 ───

  Future<void> _hivePutMessage(MessageModel msg) async {
    try {
      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);
      await box.put(msg.hiveKey, msg.toJson());
    } catch (e) {
      _log.warning('Hive 写入消息失败: $e');
    }
  }

  Future<void> _hiveReplaceKey(MessageModel msg) async {
    try {
      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);
      // 先 put 新 key 再 delete 旧 key，避免 delete 成功 put 失败导致消息丢失
      await box.put(msg.hiveKey, msg.toJson());
      await box.delete('local_${msg.localId}');
    } catch (e) {
      _log.warning('Hive 替换 key 失败: $e');
    }
  }

  void _appendMessage(MessageModel msg) {
    final current = state;
    if (current is! ChatLoaded) return;
    final updated = [...current.messages, msg]
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    state = ChatLoaded(
      conversationId: conversationId,
      messages: updated,
      hasMore: current.hasMore,
      currentUserId: current.currentUserId,
      sendError: current.sendError,
      loadMoreError: current.loadMoreError,
    );
  }

  void _replaceMessage(MessageModel msg) {
    final current = state;
    if (current is! ChatLoaded) return;
    final updated = current.messages
        .map((m) => m.localId == msg.localId ? msg : m)
        .toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    state = ChatLoaded(
      conversationId: conversationId,
      messages: updated,
      hasMore: current.hasMore,
      currentUserId: current.currentUserId,
      sendError: current.sendError,
      loadMoreError: current.loadMoreError,
    );
  }

  void _updateMessageStatus(int msgId, MessageStatus status) {
    final current = state;
    if (current is! ChatLoaded) return;
    final updated = current.messages.map((m) {
      if (m.msgId == msgId) {
        final newMsg = m.copyWith(status: status);
        _hivePutMessage(newMsg);
        return newMsg;
      }
      return m;
    }).toList();
    state = ChatLoaded(
      conversationId: conversationId,
      messages: updated,
      hasMore: current.hasMore,
      currentUserId: current.currentUserId,
      sendError: current.sendError,
      loadMoreError: current.loadMoreError,
    );
  }

  bool _existsInState(MessageModel msg) {
    final current = state;
    if (current is! ChatLoaded) return false;
    return current.messages
        .any((m) => m.msgId == msg.msgId || m.localId == msg.localId);
  }

  void onMessagesPulled(PullMessagesResp resp) => _syncFromServer();
}

final chatNotifierProvider =
    NotifierProvider.family<ChatNotifier, ChatState, String>(ChatNotifier.new);
