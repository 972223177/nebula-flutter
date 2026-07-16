import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 好友仓库。
///
/// 负责与后端 friend/user 模块通信：好友 CRUD、好友申请、用户搜索。
class FriendRepository {
  // ignore: prefer_initializing_formals
  FriendRepository({required GrpcCodec codec}) : _codec = codec;

  final GrpcCodec _codec;

  /// 拉取好友申请列表。
  Future<FriendRequestsResp> requests({
    FriendRequestDirection direction = FriendRequestDirection.INCOMING,
    ReadOnlyCancelToken? cancelToken,
  }) {
    final request = FriendRequestsReq(direction: direction);
    return _codec.sendRequest<FriendRequestsReq, FriendRequestsResp>(
      method: ApiMethods.friendRequests,
      request: request,
      fromBuffer: FriendRequestsResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 搜索用户。
  Future<SearchUserResp> searchUser(
    String keyword, {
    int cursor = 0,
    int limit = 20,
    ReadOnlyCancelToken? cancelToken,
  }) {
    final request = SearchUserReq(
      keyword: keyword,
      cursor: Int64(cursor),
      limit: limit,
    );
    return _codec.sendRequest<SearchUserReq, SearchUserResp>(
      method: ApiMethods.userSearch,
      request: request,
      fromBuffer: SearchUserResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 发送好友申请。
  Future<FriendAddResp> add(int toUid, {String? message, ReadOnlyCancelToken? cancelToken}) {
    final request = FriendAddReq(
      toUid: Int64(toUid),
      message: message ?? '',
    );
    return _codec.sendRequest<FriendAddReq, FriendAddResp>(
      method: ApiMethods.friendAdd,
      request: request,
      fromBuffer: FriendAddResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 同意好友申请。
  Future<void> accept(int requestId, {ReadOnlyCancelToken? cancelToken}) async {
    final request = FriendAcceptReq(requestId: Int64(requestId));
    await _codec.send(
      method: ApiMethods.friendAccept,
      request: request,
      cancelToken: cancelToken,
    );
  }

  /// 拒绝好友申请。
  Future<void> reject(int requestId, {ReadOnlyCancelToken? cancelToken}) async {
    final request = FriendRejectReq(requestId: Int64(requestId));
    await _codec.send(
      method: ApiMethods.friendReject,
      request: request,
      cancelToken: cancelToken,
    );
  }

  /// 删除好友。
  Future<void> delete(int uid, {ReadOnlyCancelToken? cancelToken}) async {
    final request = FriendDeleteReq(uid: Int64(uid));
    await _codec.send(
      method: ApiMethods.friendDelete,
      request: request,
      cancelToken: cancelToken,
    );
  }

  /// 拉取好友列表。
  Future<FriendListResp> list({int cursor = 0, int limit = 50, ReadOnlyCancelToken? cancelToken}) {
    final request = FriendListReq(
      cursor: Int64(cursor),
      limit: limit,
    );
    return _codec.sendRequest<FriendListReq, FriendListResp>(
      method: ApiMethods.friendList,
      request: request,
      fromBuffer: FriendListResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 批量查询当前用户与目标用户的关系。
  Future<FriendBatchCheckRelationResp> batchCheck(List<int> uids, {ReadOnlyCancelToken? cancelToken}) {
    final request = FriendBatchCheckRelationReq(
      uids: uids.map((id) => Int64(id)).toList(),
    );
    return _codec.sendRequest<FriendBatchCheckRelationReq, FriendBatchCheckRelationResp>(
      method: ApiMethods.friendBatchCheck,
      request: request,
      fromBuffer: FriendBatchCheckRelationResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  /// 批量获取用户资料（昵称/头像）。
  ///
  /// 用于 FRIEND_ACCEPTED push 补全好友资料——该 push 仅带 uid，
  /// 不含 username/displayName/avatarUrl，需主动向 [ApiMethods.userBatchGet] 拉取。
  Future<BatchGetUserResp> userBatchGet(List<int> uids, {ReadOnlyCancelToken? cancelToken}) {
    final request = BatchIdRequest(
      uids: uids.map((id) => Int64(id)).toList(),
    );
    return _codec.sendRequest<BatchIdRequest, BatchGetUserResp>(
      method: ApiMethods.userBatchGet,
      request: request,
      fromBuffer: BatchGetUserResp.fromBuffer,
      cancelToken: cancelToken,
    );
  }
}
