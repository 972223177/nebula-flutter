import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

/// 会话仓库。
///
/// 负责与后端 conversation 模块通信。
class ConversationRepository {
  ConversationRepository({required GrpcCodec codec})
      // ignore: prefer_initializing_formals
      : _codec = codec;

  final GrpcCodec _codec;

  /// 拉取会话列表。
  Future<ConvListResp> list({int limit = 50, int cursor = 0}) {
    final request = ConvListReq(limit: limit, cursor: Int64(cursor));
    return _codec.sendRequest<ConvListReq, ConvListResp>(
      method: ApiMethods.conversationList,
      request: request,
      fromBuffer: ConvListResp.fromBuffer,
    );
  }

  /// 创建或恢复到好友的私聊会话（幂等）。
  ///
  /// 返回创建的会话 ID。双方必须是好友。
  Future<String> createPrivate(int uid, {CancelToken? cancelToken}) {
    final request = CreatePrivateConversationReq(uid: Int64(uid));
    return _codec
        .sendRequest<CreatePrivateConversationReq, CreatePrivateConversationResp>(
          method: ApiMethods.conversationCreatePrivate,
          request: request,
          fromBuffer: CreatePrivateConversationResp.fromBuffer,
          cancelToken: cancelToken,
        )
        .then((r) => r.conversationId);
  }

  /// 删除会话（软删除当前用户 member）。
  ///
  /// 服务端无 response body，用空 [ConvListResp] 作为响应类型占位。
  Future<void> delete(String conversationId) {
    final request = DeleteConversationReq(conversationId: conversationId);
    return _codec
        .sendRequest<DeleteConversationReq, ConvListResp>(
          method: ApiMethods.conversationDelete,
          request: request,
          fromBuffer: (_) => ConvListResp(),
        )
        .then((_) {});
  }

  /// 查询群成员列表。
  Future<GroupMembersResp> groupMembers(String conversationId) {
    final request = GroupMembersReq(conversationId: conversationId);
    return _codec.sendRequest<GroupMembersReq, GroupMembersResp>(
      method: ApiMethods.conversationGroupMembers,
      request: request,
      fromBuffer: GroupMembersResp.fromBuffer,
    );
  }
}
