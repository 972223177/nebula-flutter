import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';

/// 验证 `UserInfoDao.upsertIfAbsent` 语义(Phase 6 群成员 enrich 用)。
///
/// 行为契约:
/// - 行不存在 → 插入(返回 1)
/// - 行已存在 → 跳过,不覆盖(返回 0)
/// - 与 [UserInfoDao.upsert] 区别:后者会 PK 冲突覆盖
void main() {
  late AppDatabase db;
  late dynamic dao; // UserInfoDao(避免 .g 引用问题)

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = db.userInfoDao;
  });

  tearDown(() async => await db.close());

  test('行不存在 → 插入', () async {
    final inserted = await dao.upsertIfAbsent(const UserInfoModel(
      uid: 1,
      username: 'alice',
      displayName: 'Alice',
      avatarUrl: 'avatar-1',
      updatedAt: 1000,
    ));
    expect(inserted, equals(1));
    final row = await dao.findByUid(1);
    expect(row, isNotNull);
    expect(row!.displayName, equals('Alice'));
  });

  test('行已存在 → 跳过不覆盖', () async {
    await dao.upsert(const UserInfoModel(
      uid: 1,
      username: 'alice',
      displayName: 'Original',
      avatarUrl: 'avatar-orig',
      updatedAt: 1000,
    ));
    final inserted = await dao.upsertIfAbsent(const UserInfoModel(
      uid: 1,
      username: 'alice',
      displayName: 'Should Not Apply',
      avatarUrl: 'should-not-apply',
      updatedAt: 99999, // 更新时间更晚,但应被忽略
    ));
    expect(inserted, equals(0));
    final row = await dao.findByUid(1);
    expect(row!.displayName, equals('Original')); // 保留原值
    expect(row.avatarUrl, equals('avatar-orig'));
    expect(row.updatedAt, equals(1000)); // 保留原时间
  });

  test('upsert vs upsertIfAbsent 语义对比', () async {
    // upsert:覆盖
    await dao.upsert(const UserInfoModel(
      uid: 1,
      username: 'alice',
      displayName: 'v1',
      updatedAt: 1000,
    ));
    await dao.upsert(const UserInfoModel(
      uid: 1,
      username: 'alice',
      displayName: 'v2',
      updatedAt: 2000,
    ));
    expect((await dao.findByUid(1))!.displayName, equals('v2'));

    // upsertIfAbsent:不覆盖
    await dao.upsert(const UserInfoModel(
      uid: 2,
      username: 'bob',
      displayName: 'v1',
      updatedAt: 1000,
    ));
    await dao.upsertIfAbsent(const UserInfoModel(
      uid: 2,
      username: 'bob',
      displayName: 'v2',
      updatedAt: 2000,
    ));
    expect((await dao.findByUid(2))!.displayName, equals('v1'));
  });

  group('upsertBatch (性能项 B4)', () {
    test('一次性写入 N 条用户资料', () async {
      await dao.upsertBatch([
        const UserInfoModel(uid: 10, username: 'x', displayName: 'X', updatedAt: 1),
        const UserInfoModel(uid: 11, username: 'y', displayName: 'Y', updatedAt: 2),
      ]);
      expect((await dao.findByUid(10))!.displayName, equals('X'));
      expect((await dao.findByUid(11))!.displayName, equals('Y'));
    });

    test('复合 PK 冲突时按 PK 更新(覆盖 displayName)', () async {
      await dao.upsertBatch([const UserInfoModel(uid: 10, username: 'x', displayName: 'X1', updatedAt: 1)]);
      await dao.upsertBatch([const UserInfoModel(uid: 10, username: 'x', displayName: 'X2', updatedAt: 2)]);
      expect((await dao.findByUid(10))!.displayName, equals('X2'));
    });
  });
}
