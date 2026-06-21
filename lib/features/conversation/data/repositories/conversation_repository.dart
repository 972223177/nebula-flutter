import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

/// 会话仓库。
///
/// 负责与后端 conversation 模块通信：拉取会话列表、查询群成员。
/// CONN-06 断连补偿流程中需要调用 [list] 和 [groupMembers] 来恢复会话视图。
///
/// 业务转换（Proto → Domain Model、缓存写入、Provider 状态更新）
/// 留待 Phase 2 由 ConversationList / GroupNotifier 消费本仓库输出后完成。
class ConversationRepository {
  ConversationRepository({required GrpcCodec codec})
      // ignore: prefer_initializing_formals
      : _codec = codec;

  final GrpcCodec _codec;

  /// 拉取会话列表。
  ///
  /// 用于 CONN-06 断连补偿第 5 步：重连后刷新会话视图。
  /// [limit] 单次拉取上限，默认 50。
  /// [cursor] 分页游标（0 表示首页）。
  Future<ConvListResp> list({int limit = 50, int cursor = 0}) {
    final request = ConvListReq(
      limit: limit,
      cursor: Int64(cursor),
    );
    return _codec.sendRequest<ConvListReq, ConvListResp>(
      method: ApiMethods.conversationList,
      request: request,
      fromBuffer: ConvListResp.fromBuffer,
    );
  }

  /// 查询群成员列表。
  ///
  /// 用于 CONN-06 断连补偿第 5 步：重连后刷新群成员信息。
  /// [conversationId] 群会话 ID。
  Future<GroupMembersResp> groupMembers(String conversationId) {
    final request = GroupMembersReq(conversationId: conversationId);
    return _codec.sendRequest<GroupMembersReq, GroupMembersResp>(
      method: ApiMethods.conversationGroupMembers,
      request: request,
      fromBuffer: GroupMembersResp.fromBuffer,
    );
  }
}
