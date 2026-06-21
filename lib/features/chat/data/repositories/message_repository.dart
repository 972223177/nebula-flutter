import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

/// 消息仓库。
///
/// 负责与后端 message 模块通信：查询会话最新序列号、拉取历史/新消息。
/// CONN-06 断连补偿流程中需要调用 [getSeq] 和 [pull] 来同步离线期间的消息。
///
/// 业务转换（Proto → Domain Model、缓存写入、Provider 状态更新）
/// 留待 Phase 2 由 MessageNotifier 消费本仓库输出后完成。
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
    );
  }
}
