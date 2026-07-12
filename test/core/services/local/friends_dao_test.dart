import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';

/// 验证 `FriendsDao.upsertBatch`(性能项 B4:把 N 条逐条 upsert 合并为单事务)。
///
/// 行为契约:
/// - 一次性写入 N 条好友,watchAll 返回全部
/// - 复合 PK (userId, uid) 冲突时按 PK 更新(只覆盖 companion 提供的列)
/// - 不跨 userId 串写(多用户隔离)
void main() {
  late AppDatabase db;
  const userId = '100';

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('upsertBatch 一次性写入 N 条好友', () async {
    await db.friendsDao.upsertBatch(
      [
        const FriendModel(uid: 1, username: 'a', displayName: 'Alice', status: 'active', createdAt: 1),
        const FriendModel(uid: 2, username: 'b', displayName: 'Bob', status: 'active', createdAt: 2),
        const FriendModel(uid: 3, username: 'c', displayName: 'Carol', status: 'active', createdAt: 3),
      ],
      userId: userId,
    );
    final all = await db.friendsDao.watchAll(userId).first;
    expect(all, hasLength(3));
    expect(all.map((f) => f.uid).toSet(), {1, 2, 3});
  });

  test('upsertBatch 复合 PK 冲突时按 PK 更新(displayName 变更)', () async {
    await db.friendsDao.upsertBatch(
      [
        const FriendModel(uid: 1, username: 'a', displayName: 'Alice', status: 'active', createdAt: 1),
      ],
      userId: userId,
    );
    await db.friendsDao.upsertBatch(
      [
        const FriendModel(uid: 1, username: 'a', displayName: 'Alice2', status: 'active', createdAt: 1),
      ],
      userId: userId,
    );
    final all = await db.friendsDao.watchAll(userId).first;
    expect(all, hasLength(1));
    expect(all.first.displayName, 'Alice2');
  });

  test('upsertBatch 不跨 userId 串写(复合 PK 隔离)', () async {
    await db.friendsDao.upsertBatch(
      [
        const FriendModel(uid: 1, username: 'a', displayName: 'Alice', status: 'active', createdAt: 1),
      ],
      userId: userId,
    );
    final other = await db.friendsDao.watchAll('999').first;
    expect(other, isEmpty);
  });
}
