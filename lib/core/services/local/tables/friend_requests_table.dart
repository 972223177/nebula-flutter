import 'package:drift/drift.dart';

import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';

/// 好友申请表 — Drift 表定义
///
/// 主键 requestId autoIncrement(服务端分配)
/// 复合索引 (to_uid, status, created_at DESC) 命中「我的待处理请求」查询
@DataClassName('FriendRequest')
@TableIndex(
  name: 'idx_req_to_status_created',
  columns: {#toUid, #status, #createdAt},
)
class FriendRequests extends Table {
  @override
  String get tableName => 'friend_requests';

  // autoIncrement() 的列即为主键,无需 override primaryKey(Drift 限制)
  IntColumn get requestId => integer().autoIncrement()();
  IntColumn get fromUid => integer()();
  IntColumn get toUid => integer()();
  TextColumn get message => text().withLength(max: 256).nullable()();
  IntColumn get status =>
      /// 好友申请状态,存 [FriendRequestStatus] 枚举整型值
      /// (PENDING=0/ACCEPTED=1/REQUEST_REJECTED=2),与 proto/SQL DDL 一致。
      integer().withDefault(Constant(FriendRequestStatus.PENDING.value))();
  TextColumn get fromUsername => text().withLength(max: 64).nullable()();
  TextColumn get fromAvatar => text().withLength(max: 512).nullable()();
  IntColumn get createdAt => integer()();
}
