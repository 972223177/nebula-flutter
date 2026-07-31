import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';

/// Push 事件处理辅助类。
///
/// 从 [ChatNotifier] 拆分出 deliverAck / readReceipt / messagesPulled
/// 等 push 事件的写库逻辑，减少 notifier 文件大小。
class ChatPushHandler {
  final String conversationId;
  final Ref _ref;
  final List<int> pendingAcks;

  /// 回调：将批量拉到的消息写入 DB 并更新 hasMore。
  void Function(PullMessagesResp) writeMessagesToDb = (_) {};

  ChatPushHandler({
    required this.conversationId,
    required this._ref,
    List<int>? pendingAcks,
  }) : pendingAcks = pendingAcks ?? [];

  /// 接收 DELIVERY_ACK push 事件。
  ///
  /// [isLoaded] 为 false 时缓存 msgId 到 [pendingAcks]，
  /// 等待 state 就绪后通过 [flushPendingAcks] 回放。
  Future<void> onDeliveryAck(
    dynamic ack,
    dynamic state, {
    bool isLoaded = true,
  }) async {
    if (ack.conversationId != conversationId) return;
    final msgId = ack.msgId.toInt();
    if (!isLoaded) {
      pendingAcks.add(msgId);
      return;
    }
    final dao = _ref.read(messagesDaoProvider);
    // Check for ChatLoaded via duck-typing (avoids circular import)
    if (state.runtimeType.toString() != 'ChatLoaded') return;
    final messages = state.messages as List<MessageModel>;
    for (final m in messages) {
      if (m.msgId == msgId) {
        await dao.upsert(m.copyWith(status: MessageStatus.delivered));
        break;
      }
    }
  }

  /// 回放缓存的 DELIVERY_ACK（state 首次变为 ChatLoaded 时调用）。
  void flushPendingAcks(List<MessageModel> messages) {
    if (pendingAcks.isEmpty) return;
    final dao = _ref.read(messagesDaoProvider);
    final pending = List<int>.from(pendingAcks);
    pendingAcks.clear();
    for (final msgId in pending) {
      for (final m in messages) {
        if (m.msgId == msgId) {
          dao.upsert(m.copyWith(status: MessageStatus.delivered));
          break;
        }
      }
    }
  }

  /// 接收 READ_RECEIPT push 事件。
  Future<void> onReadReceipt(
    dynamic receipt,
    List<MessageModel> messages,
  ) async {
    if (receipt.conversationId != conversationId) return;
    if (messages.isEmpty) return;
    final dao = _ref.read(messagesDaoProvider);
    final msgId = receipt.msgId.toInt();
    for (final m in messages) {
      if (m.msgId == msgId) {
        await dao.upsert(m.copyWith(status: MessageStatus.read));
        break;
      }
    }
  }

  /// 供 ReconnectCompensationService 调用：数据已拉好，仅写库。
  void onMessagesPulled(PullMessagesResp resp) {
    writeMessagesToDb(resp);
  }
}
