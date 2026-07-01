import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

/// 群聊仓库。
///
/// 封装群聊 CRUD RPC，遵循 ConversationRepository 的 GrpcCodec 模式。
class GroupRepository {
  GroupRepository({required GrpcCodec codec})
      // ignore: prefer_initializing_formals
      : _codec = codec;

  final GrpcCodec _codec;

  /// 创建群聊。
  Future<CreateGroupResp> create(String name, List<int> memberUids, {CancelToken? cancelToken}) {
    final request = CreateGroupReq(
      name: name,
      memberUids: memberUids.map((u) => Int64(u)).toList(),
    );
    return _codec.sendRequest<CreateGroupReq, CreateGroupResp>(
      method: ApiMethods.groupCreate,
      request: request,
      fromBuffer: CreateGroupResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 邀请成员入群。
  Future<ConvListResp> invite(String groupId, List<int> uids, {CancelToken? cancelToken}) {
    final request = InviteMemberReq(
      conversationId: groupId,
      uids: uids.map((u) => Int64(u)).toList(),
    );
    return _codec.sendRequest<InviteMemberReq, ConvListResp>(
      method: ApiMethods.groupInvite,
      request: request,
      fromBuffer: ConvListResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 退出群聊。
  Future<void> leave(String groupId, {CancelToken? cancelToken}) async {
    final request = LeaveGroupReq(conversationId: groupId);
    await _codec.sendRequest<LeaveGroupReq, ConvListResp>(
      method: ApiMethods.groupLeave,
      request: request,
      fromBuffer: ConvListResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 踢出成员。
  Future<void> kick(String groupId, int uid, {CancelToken? cancelToken}) async {
    final request = KickMemberReq(
      conversationId: groupId,
      uid: Int64(uid),
    );
    await _codec.sendRequest<KickMemberReq, ConvListResp>(
      method: ApiMethods.groupKick,
      request: request,
      fromBuffer: ConvListResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 编辑群信息（群名 / 头像）。
  Future<void> update(String groupId, {String? name, String? avatarUrl, CancelToken? cancelToken}) async {
    final request = EditGroupReq(
      conversationId: groupId,
      name: name ?? '',
      avatarUrl: avatarUrl ?? '',
    );
    await _codec.sendRequest<EditGroupReq, ConvListResp>(
      method: ApiMethods.groupEdit,
      request: request,
      fromBuffer: ConvListResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 查询群成员列表（复用已有 API）。
  Future<GroupMembersResp> groupMembers(String groupId, {CancelToken? cancelToken}) {
    final request = GroupMembersReq(conversationId: groupId);
    return _codec.sendRequest<GroupMembersReq, GroupMembersResp>(
      method: ApiMethods.conversationGroupMembers,
      request: request,
      fromBuffer: GroupMembersResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }
}
