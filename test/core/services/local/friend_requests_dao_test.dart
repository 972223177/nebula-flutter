import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';

/// 验证 `FriendRequestsDao.upsertBatch`(性能项 B4:把 N 条逐条 upsert 合并为单事务)。
///
/// 行为契约:
/// - 新请求(requestId=0)批量写入并由 autoIncrement 分配不同 id
/// - 已存在 requestId 按 PK 更新 status(不新增行)
void main() {
  late AppDatabase db;
  const userId = 100;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('upsertBatch 新请求(requestId=0)批量写入并分配自增 id', () async {
    await db.friendRequestsDao.upsertBatch([
      const FriendRequestModel(requestId: 0, fromUid: 1, toUid: userId, status: FriendRequestStatus.PENDING, createdAt: 1),
      const FriendRequestModel(requestId: 0, fromUid: 2, toUid: userId, status: FriendRequestStatus.PENDING, createdAt: 2),
    ]);
    final all = await db.friendRequestsDao.watchAll(userId).first;
    expect(all, hasLength(2));
    expect(all.map((r) => r.requestId).toSet().length, 2); // 不同 id
  });

  test('upsertBatch 已存在 requestId 按 PK 更新 status', () async {
    await db.friendRequestsDao.upsertBatch([
      const FriendRequestModel(requestId: 1, fromUid: 1, toUid: userId, status: FriendRequestStatus.PENDING, createdAt: 1),
    ]);
    await db.friendRequestsDao.upsertBatch([
      const FriendRequestModel(requestId: 1, fromUid: 1, toUid: userId, status: FriendRequestStatus.ACCEPTED, createdAt: 1),
    ]);
    final all = await db.friendRequestsDao.watchAll(userId).first;
    expect(all, hasLength(1));
    expect(all.first.status, FriendRequestStatus.ACCEPTED);
  });
}
