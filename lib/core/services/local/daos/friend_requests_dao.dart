import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/friend_requests_table.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/models/friend_model.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';

part 'friend_requests_dao.g.dart';

/// 好友申请 DAO — Stream watch 是 SSOT 唯一读取入口
///
/// 三件套:watchPending / upsert / deleteById
/// 主键 requestId autoIncrement,SENDING 时 Value.absent()
@DriftAccessor(tables: [FriendRequests])
class FriendRequestsDao extends DatabaseAccessor<AppDatabase>
    with _$FriendRequestsDaoMixin {
  FriendRequestsDao(super.db);

  /// 订阅指定用户收到的待处理申请
  /// 命中 idx_req_to_status_created 索引
  Stream<List<FriendRequestModel>> watchPending(int toUid) {
    final query = select(friendRequests)
      ..where(
          (r) => r.toUid.equals(toUid) & r.status.equals(FriendRequestStatus.PENDING.value))
      ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 订阅指定用户收到的全部申请(含已接受/已拒绝)
  Stream<List<FriendRequestModel>> watchAll(int toUid) {
    final query = select(friendRequests)
      ..where((r) => r.toUid.equals(toUid))
      ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 写入或更新
  /// requestId 若是新申请(服务端尚未分配),传 Value.absent() 让 autoIncrement 接管
  Future<int> upsert(FriendRequestModel model) {
    return into(friendRequests).insertOnConflictUpdate(_toCompanion(model));
  }

  /// 批量 upsert(请求列表拉取/同步用,避免 N 次单条 IO — 性能项 B4)。
  ///
  /// 在单个事务内一次性写入,语义与 [upsert] 完全一致(只更新 companion 提供的
  /// 列,绝不丢列),仅把 N 次 IO 合并为 1 次。
  Future<void> upsertBatch(List<FriendRequestModel> models) {
    return batch((b) {
      b.insertAll(
        friendRequests,
        models.map(_toCompanion),
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// 删除指定 requestId
  Future<int> deleteById(int requestId) {
    return (delete(friendRequests)
          ..where((r) => r.requestId.equals(requestId)))
        .go();
  }

  /// 按 requestId 反查申请行。
  ///
  /// 用于 accept 路径：服务端已接受后需 fromUid 以本地预写好友行
  /// （避免 FRIEND_ACCEPTED push 丢失/离线时好友不落地）。
  Future<FriendRequestModel?> findByRequestId(int requestId) async {
    final row = await (select(friendRequests)
          ..where((r) => r.requestId.equals(requestId)))
        .getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  /// 原子更新指定 requestId 的 status。
  ///
  /// 用于 acceptRequest / rejectRequest 路径:服务端已变更 status,
  /// 本地无需 read-modify-write 直接 UPDATE。SQL `UPDATE ... SET status = ?`
  /// 原子操作,避免与 push 路径并发写时的 race condition。
  ///
  /// 返回受影响的行数(0 表示 requestId 不存在)。
  Future<int> updateStatus({
    required int requestId,
    required FriendRequestStatus status,
  }) {
    return (update(friendRequests)
          ..where((r) => r.requestId.equals(requestId)))
        .write(FriendRequestsCompanion(status: Value(status.value)));
  }

  // ── Drift Row ↔ Domain Model 转换 ──

  FriendRequestsCompanion _toCompanion(FriendRequestModel m) {
    return FriendRequestsCompanion(
      requestId:
          m.requestId == 0 ? const Value.absent() : Value(m.requestId),
      fromUid: Value(m.fromUid),
      toUid: Value(m.toUid),
      message: Value(m.message),
      status: Value(m.status.value),
      fromUsername: Value(m.fromUsername),
      fromAvatar: Value(m.fromAvatar),
      createdAt: Value(m.createdAt ?? serverClock.nowMs()),
    );
  }

  FriendRequestModel _toModel(FriendRequest data) {
    // 整型枚举值越界(历史脏数据)兜底为 [FriendRequestStatus.PENDING],
    // 避免 [FriendRequestStatus.valueOf] 返回 null 导致渲染崩溃。
    return FriendRequestModel(
      requestId: data.requestId,
      fromUid: data.fromUid,
      toUid: data.toUid,
      fromUsername: data.fromUsername,
      fromAvatar: data.fromAvatar,
      message: data.message,
      status: FriendRequestStatus.valueOf(data.status) ??
          FriendRequestStatus.PENDING,
      createdAt: data.createdAt,
    );
  }
}
