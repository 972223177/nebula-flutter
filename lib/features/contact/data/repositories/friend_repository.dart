import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';

/// 好友仓库。
///
/// 负责与后端 friend 模块通信：拉取好友列表、查询好友申请。
/// CONN-06 断连补偿流程中需要调用 [requests] 来恢复好友申请状态。
///
/// 业务转换（Proto → Domain Model、缓存写入、Provider 状态更新）
/// 留待 Phase 2 由 ContactNotifier 消费本仓库输出后完成。
class FriendRepository {
  FriendRepository({required GrpcCodec codec})
      // ignore: prefer_initializing_formals
      : _codec = codec;

  final GrpcCodec _codec;

  /// 拉取好友申请列表。
  ///
  /// 用于 CONN-06 断连补偿第 5 步：重连后刷新好友申请红点。
  Future<FriendRequestsResp> requests() {
    final request = FriendRequestsReq();
    return _codec.sendRequest<FriendRequestsReq, FriendRequestsResp>(
      method: ApiMethods.friendRequests,
      request: request,
      fromBuffer: FriendRequestsResp.fromBuffer,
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
}
