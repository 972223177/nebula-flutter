import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/generated/nebula/chat/chat.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';

/// 消息仓库。
///
/// 负责与后端 message/chat 模块通信：查询序列号、拉取消息、发送消息、标记已读。
class MessageRepository {
  MessageRepository({required GrpcCodec codec})
      // ignore: prefer_initializing_formals
      : _codec = codec;

  final GrpcCodec _codec;

  /// 查询指定会话的最新序列号。
  ///
  /// 用于 CONN-06 断连补偿第 3 步：判断是否存在 seq 间隙。
  /// [conversationId] 会话 ID。
  Future<MessageSeqResp> getSeq(String conversationId) {
    final request = MessageSeqReq(conversationId: conversationId);
    return _codec.sendRequest<MessageSeqReq, MessageSeqResp>(
      method: ApiMethods.messageSeq,
      request: request,
      fromBuffer: MessageSeqResp.fromBuffer,
    );
  }

  /// 发送消息。
  ///
  /// [conversationId] 目标会话 ID。
  /// [content] 文本内容。
  /// [clientMessageId] 幂等 ID（UUID v4），由 ChatNotifier 生成并传入。
  /// [messageType] 消息类型，默认 TEXT。
  /// [clientTs] 客户端时间戳，默认当前时间。
  /// [idempotent] 是否幂等（默认 true）。chat/send 依赖服务端 SETNX(clientMessageId)
  /// 去重，重发安全。设为 true 后，连接断开缓冲期间发送的消息在重连时会被 flush
  /// 重新发送（而非 drain 丢弃），从而保证离线期间的消息不丢失。
  /// [priority] 请求优先级（默认 critical）。chat/send 是用户感知操作，
  /// flush 时优先于 normal 优先级发送。
  Future<SendMessageResp> send({
    required String conversationId,
    required String content,
    required String clientMessageId,
    ChatContentType messageType = ChatContentType.TEXT,
    int? clientTs,
    int? targetUid,
    CancelToken? cancelToken,
    bool idempotent = true,
    RequestPriority priority = RequestPriority.critical,
  }) {
    final request = SendMessageReq(
      conversationId: conversationId,
      content: content,
      clientMessageId: clientMessageId,
      messageType: messageType,
      clientTs: Int64(clientTs ?? serverClock.nowMs()),
      targetUid: targetUid != null ? Int64(targetUid) : null,
    );
    return _codec.sendRequest<SendMessageReq, SendMessageResp>(
      method: ApiMethods.chatSend,
      request: request,
      fromBuffer: SendMessageResp.fromBuffer,
      cancelToken: cancelToken,
      idempotent: idempotent,
      priority: priority,
    );
  }

  /// 标记会话中读到 [lastReadMsgId]。
  ///
  /// 服务端以此消息 ID 为锚点生成 READ_RECEIPT push 推送给会话内其他成员，
  /// 供对端把"未读 1"消除、"已读 ✓✓"更新。
  ///
  /// - 仅对**自己发出的消息**产生回执：对端发的消息由对端触发 read。
  /// - [lastReadMsgId] 取**当前会话可见窗口中本端未读最大 msgId**（不是最新一条），
  ///   避免一次 read 把后续未读消息也"顺手"标为已读。
  /// - 后端无响应体（仅 ACK 200），用 [GrpcCodec.send] 不反序列化。
  Future<void> read({
    required String conversationId,
    required int lastReadMsgId,
    CancelToken? cancelToken,
  }) {
    final request = ReadReportReq(
      conversationId: conversationId,
      lastReadMsgId: Int64(lastReadMsgId),
    );
    return _codec.send(
      method: ApiMethods.messageRead,
      request: request,
      cancelToken: cancelToken,
    );
  }

  /// 拉取会话消息（向前/向后）。
  ///
  /// 用于 CONN-06 断连补偿第 4 步：seq 间隙补拉。
  /// [conversationId] 会话 ID。
  /// [direction] 拉取方向：[ApiMethods.pullForward]（拉新消息）或 [ApiMethods.pullBackward]（拉历史）。
  /// [cursor] 起始位置（0 表示从最新/最旧开始）。
  /// [limit] 单次拉取上限，默认 50。
  Future<PullMessagesResp> pull(
    String conversationId, {
    int cursor = 0,
    int limit = 50,
    required String direction,
    CancelToken? cancelToken,
  }) {
    final request = PullMessagesReq(
      conversationId: conversationId,
      cursor: Int64(cursor),
      limit: limit,
      direction: direction,
    );
    return _codec.sendRequest<PullMessagesReq, PullMessagesResp>(
      method: ApiMethods.messagePull,
      request: request,
      fromBuffer: PullMessagesResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }
}
