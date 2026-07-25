import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/conversation_touchpoint.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/http2_error_codes.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/services/user_info_service.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

/// 消息发送管线辅助类。
///
/// 从 [ChatNotifier] 拆分出 `_sendModel` 和 `_touchConversation`，
/// 封装 RPC 发送、服务端响应处理、新会话创建、user/batchGet 查名等逻辑。
class ChatMessageSender {
  final String conversationId;
  final String _userId;
  final Ref _ref;
  final NebulaLogger _log;

  ChatMessageSender({
    required this.conversationId,
    required this._userId,
    required this._ref,
    required this._log,
  });

  /// 通知会话列表刷新元数据（走 ConversationTouchpoint）。
  Future<void> touchConversation({
    required String preview,
    required int timestamp,
  }) async {
    try {
      await _ref
          .read(conversationTouchpointProvider)
          .onMessageLanded(
            conversationId: conversationId,
            preview: preview,
            timestamp: timestamp,
          );
    } catch (e) {
      _log.warning('通知会话元数据更新失败: $e');
    }
  }

  /// 将消息发送到服务端并更新 DB。
  ///
  /// 成功后写入 SENT 状态（含 serverTs/msgId/seq），
  /// 失败则标记为 failed，并调用 [onError] 回调。
  Future<void> sendModel(
    MessageModel model,
    CancelToken token, {
    required Future<MessageModel?> Function(String localId) findByClientId,
    required Future<void> Function(MessageModel) upsert,
    required void Function(String error) onError,
    required Future<ConversationModel?> Function(String convId) findConvById,
    required Future<void> Function(ConversationModel) upsertConv,
  }) async {
    final dao = _ref.read(messagesDaoProvider);
    try {
      final repo = _ref.read(messageRepositoryProvider);

      // targetUid 仅用于服务端创建/恢复会话；已有会话不需要
      int? targetUid;
      final existingConv = await findConvById(model.conversationId);
      if (existingConv == null) {
        final myUid = int.tryParse(_userId) ?? 0;
        targetUid = ConversationIdUtils.extractPeerUid(
          model.conversationId,
          myUid,
        );
      }

      final sentAt = DateTime.now().millisecondsSinceEpoch;
      // chat/send 显式标注 idempotent=true + priority=critical：
      // 服务端 SETNX(clientMessageId) 天然幂等，连接断开缓冲期间发送的消息在
      // 重连时会被 GrpcCaller.flushSendBuffer 重新发送（而非 drain 丢弃）。
      // critical 优先级保证 flush 时优先于 normal 请求发送。
      final resp = await repo
          .send(
            conversationId: model.conversationId,
            content: model.content,
            clientMessageId: model.localId,
            clientTs: model.clientTs,
            targetUid: targetUid,
            cancelToken: token,
            idempotent: true,
            priority: RequestPriority.critical,
          )
          .timeout(const Duration(seconds: 15));
      final receivedAt = DateTime.now().millisecondsSinceEpoch;

      // chat/send 响应含 serverTs，借机校准时钟
      if (resp.hasServerTs()) {
        serverClock.recordServerNow(
          resp.serverTs.toInt(),
          sentAtClientMs: sentAt,
          receivedAtClientMs: receivedAt,
        );
      }

      if (token.isCancelled) return;

      // 服务端可能返回实际 conversationId（懒加载场景）
      final actualConvId = resp.hasConversationId()
          ? resp.conversationId
          : model.conversationId;

      await dao.upsert(
        MessageModel(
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
        ),
      );

      // 懒加载：服务端新建/恢复了会话
      if (resp.hasConversation()) {
        await _handleNewConversation(
          resp.conversation,
          actualConvId,
          existingConv,
          token,
          upsertConv,
        );
      }
    } catch (e) {
      if (!token.isCancelled) {
        final current = await findByClientId(model.localId);
        if (current != null) {
          await dao.upsert(current.copyWith(status: MessageStatus.failed));
        }
      }
      if (token.isCancelled) return;
      // P0-G4: 错误信息区分。原始 gRPC 错误（"gRPC Error (code: 2, codeName:
      // UNKNOWN, message: HTTP/2 error: ...)"）晦涩难懂，包装为业务可读文案。
      onError(_mapSendError(e));
    }
  }

  /// 把 sendModel 抛出的 [error] 包装为业务可读文案。
  ///
  /// 优先级：
  /// 1. 取消（cancelled by user）→ '已取消'
  /// 2. HTTP/2 GOAWAY 错误码 → `Http2ErrorCode.toFriendlyMessage`
  /// 3. TimeoutException → '发送超时（30s 内未收到响应）'
  /// 4. 其他 → '发送失败'
  String _mapSendError(Object error) {
    if (error is TimeoutException) {
      return '发送超时（30s 内未收到响应）';
    }
    final goAway = Http2ErrorCode.toFriendlyMessage(error);
    if (goAway != null) {
      // GOAWAY 不一定是"发送失败"，更准确的措辞是"连接被服务端主动断开"
      return '$goAway，发送未完成';
    }
    return '发送失败';
  }

  /// 处理服务端返回的新/恢复会话：写本地会话表 + 查询对方显示名。
  Future<void> _handleNewConversation(
    dynamic protoConv,
    String actualConvId,
    ConversationModel? existingConv,
    CancelToken token,
    Future<void> Function(ConversationModel) upsertConv,
  ) async {
    final userId = int.tryParse(_userId) ?? 0;
    var conv = ConversationModel.fromProto(protoConv, userId: userId);

    // 保留 DB 中已有的显示名，避免覆盖为 conversationId（含 uid）
    if (conv.name == null || conv.name!.isEmpty) {
      if (existingConv != null &&
          existingConv.name != null &&
          existingConv.name!.isNotEmpty) {
        conv = conv.copyWith(name: existingConv.name);
      }
    }

    await upsertConv(conv);
    _log.info('会话已创建/恢复: $actualConvId');

    // 未命名私聊：通过 UserInfoService 查询对方显示名(local-first + 缓存写回)
    if ((conv.name == null || conv.name!.isEmpty) && conv.type == ConversationType.PRIVATE) {
      final peerUid = ConversationIdUtils.extractPeerUid(actualConvId, userId);
      if (peerUid != null) {
        try {
          final info =
              await _ref.read(userInfoServiceProvider).resolve(peerUid);
          if (!token.isCancelled &&
              info != null &&
              (info.displayName?.isNotEmpty ?? false)) {
            await upsertConv(conv.copyWith(name: info.displayName));
            _log.info('会话名称已更新: $actualConvId -> ${info.displayName}');
          }
        } catch (e) {
          _log.warning('查询用户信息失败: $e');
        }
      }
    }
  }
}
