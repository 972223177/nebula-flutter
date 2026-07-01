import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 好友仓库。
///
/// 负责与后端 friend/user 模块通信：好友 CRUD、好友申请、用户搜索。
class FriendRepository {
  FriendRepository({required GrpcCodec codec})
      // ignore: prefer_initializing_formals
      : _codec = codec;

  final GrpcCodec _codec;

  /// 拉取好友申请列表。
  ///
  /// [direction] 过滤方向，默认仅拉取收到的申请。
  /// 用于 CONN-06 断连补偿第 5 步：重连后刷新好友申请红点。
  Future<FriendRequestsResp> requests({
    FriendRequestDirection direction = FriendRequestDirection.INCOMING,
  }) {
    final request = FriendRequestsReq(direction: direction);
    return _codec.sendRequest<FriendRequestsReq, FriendRequestsResp>(
      method: ApiMethods.friendRequests,
      request: request,
      fromBuffer: FriendRequestsResp.fromBuffer,
    );
  }

  /// 搜索用户。
  ///
  /// [keyword] 搜索关键词（用户名/ID）。
  /// [cursor] 分页游标（0 表示首页）。
  /// [limit] 单次上限，默认 20。
  Future<SearchUserResp> searchUser(
    String keyword, {
    int cursor = 0,
    int limit = 20,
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
    );
  }

  /// 发送好友申请。
  ///
  /// [toUid] 目标用户 UID。
  /// [message] 申请附言（可选）。
  Future<FriendAddResp> add(int toUid, {String? message}) {
    final request = FriendAddReq(
      toUid: Int64(toUid),
      message: message ?? '',
    );
    return _codec.sendRequest<FriendAddReq, FriendAddResp>(
      method: ApiMethods.friendAdd,
      request: request,
      fromBuffer: FriendAddResp.fromBuffer,
    );
  }

  /// 同意好友申请。
  ///
  /// [requestId] 申请 ID。
  Future<void> accept(int requestId) async {
    final request = FriendAcceptReq(requestId: Int64(requestId));
    await _codec.sendRequest<FriendAcceptReq, FriendAddResp>(
      method: ApiMethods.friendAccept,
      request: request,
      fromBuffer: FriendAddResp.fromBuffer,
    );
  }

  /// 拒绝好友申请。
  ///
  /// [requestId] 申请 ID。
  Future<void> reject(int requestId) async {
    final request = FriendRejectReq(requestId: Int64(requestId));
    await _codec.sendRequest<FriendRejectReq, FriendAddResp>(
      method: ApiMethods.friendReject,
      request: request,
      fromBuffer: FriendAddResp.fromBuffer,
    );
  }

  /// 删除好友。
  ///
  /// [uid] 好友 UID。
  Future<void> delete(int uid) async {
    final request = FriendDeleteReq(uid: Int64(uid));
    await _codec.sendRequest<FriendDeleteReq, FriendAddResp>(
      method: ApiMethods.friendDelete,
      request: request,
      fromBuffer: FriendAddResp.fromBuffer,
    );
  }

  /// 拉取好友列表。
  ///
  /// [cursor] 分页游标（0 表示首页）。
  /// [limit] 单次拉取上限，默认 50。
  Future<FriendListResp> list({int cursor = 0, int limit = 50}) {
    final request = FriendListReq(
      cursor: Int64(cursor),
      limit: limit,
    );
    return _codec.sendRequest<FriendListReq, FriendListResp>(
      method: ApiMethods.friendList,
      request: request,
      fromBuffer: FriendListResp.fromBuffer,
    );
  }

  /// 批量查询当前用户与目标用户的关系。
  /// [uids] 目标用户 UID 列表。
  Future<FriendBatchCheckRelationResp> batchCheck(List<int> uids) {
    final request = FriendBatchCheckRelationReq(
      uids: uids.map((id) => Int64(id)).toList(),
    );
    return _codec.sendRequest<FriendBatchCheckRelationReq,
        FriendBatchCheckRelationResp>(
      method: ApiMethods.friendBatchCheck,
      request: request,
      fromBuffer: FriendBatchCheckRelationResp.fromBuffer,
    );
  }
}
