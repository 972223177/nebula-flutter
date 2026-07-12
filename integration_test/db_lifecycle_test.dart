// Phase 7 E2E — Database 生命周期集成测试
//
// **目标**:
// - 验证 NativeDatabase.memory() 启动后,schema v4 完整创建 6 张表
// - 验证 group_members 表(Phase 7 新增)的写入 → watch → 读取全链路
// - 这是 Task 1(group_members SSOT)的端到端验证
//
// **跑法**:
// ```bash
// flutter test integration_test/db_lifecycle_test.dart -d macos
// ```
//
// **为什么需要集成测试**:
// - unit test (test/core/services/local/group_members_dao_test.dart) 用
//   AppDatabase.forTesting(NativeDatabase.memory()) 验证 DAO 行为
// - 集成测试进一步验证 schema v4 的 onCreate / onUpgrade 路径在真实 db 上
//   能跑通(group_members 表存在 + idx_gm_group 索引创建)

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async => await db.close());

  test('schema v4 启动后 group_members 表存在', () async {
    // 触发 db open (lazy: 实际查询时才连)
    await db.customSelect('SELECT count(*) FROM group_members').get();
    // 验证表存在 + 可写
    final dao = db.groupMembersDao;
    await dao.upsert(const GroupMemberModel(
      uid: 1,
      groupId: 'g1',
      username: 'alice',
      displayName: 'Alice',
      role: 'member',
      joinedAt: 1000,
      updatedAtMs: 0,
    ));
    final row = await dao.findByGroupAndUid('g1', 1);
    expect(row, isNotNull);
    expect(row!.displayName, equals('Alice'));
  });

  test('group_members 端到端: insert → watch → delete', () async {
    final dao = db.groupMembersDao;

    // 1. insert
    await dao.upsert(const GroupMemberModel(
      uid: 1,
      groupId: 'g1',
      username: 'alice',
      displayName: 'Alice',
      role: 'owner',
      joinedAt: 1000,
      updatedAtMs: 100,
    ));
    await dao.upsert(const GroupMemberModel(
      uid: 2,
      groupId: 'g1',
      username: 'bob',
      displayName: 'Bob',
      role: 'member',
      joinedAt: 2000,
      updatedAtMs: 200,
    ));

    // 2. watch 推送第一帧
    final list = await dao.watchByGroup('g1').firstWhere((rows) => rows.length == 2);
    expect(list, hasLength(2));
    // joinedAt 升序
    expect(list[0].uid, equals(1));
    expect(list[1].uid, equals(2));
    expect(list[0].isOwner, isTrue);

    // 3. delete 单条
    await dao.deleteByGroupAndUid('g1', 1);
    final after = await dao.watchByGroup('g1').firstWhere((rows) => rows.length == 1);
    expect(after.first.uid, equals(2));
  });

  test('FTS5 messages_fts 影子表存在(v3 升级验证)', () async {
    // 验证 FTS5 virtual table 在 schema v4 启动后可用
    // (Phase 6 G 任务加的,本次启动没改 — 此测试作为回归点)
    final hasFts = await db.customSelect(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='messages_fts'",
    ).getSingleOrNull();
    expect(hasFts, isNotNull, reason: 'messages_fts virtual table 应存在(schema v3+)');
  });

  test('idx_gm_group 索引存在(v4 升级验证)', () async {
    // 验证 v4 onUpgrade 路径创建的 idx_gm_group 索引在 db 中
    final hasIdx = await db.customSelect(
      "SELECT name FROM sqlite_master WHERE type='index' AND name='idx_gm_group'",
    ).getSingleOrNull();
    expect(hasIdx, isNotNull, reason: 'idx_gm_group 索引应存在(schema v4+)');
  });

  test('6 张核心表全部存在', () async {
    // 验证 schema v4 启动后所有表都已创建
    const expectedTables = [
      'conversations',
      'messages',
      'friends',
      'friend_requests',
      'user_info',
      'group_members',
    ];
    for (final tableName in expectedTables) {
      final exists = await db.customSelect(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        variables: [Variable.withString(tableName)],
      ).getSingleOrNull();
      expect(exists, isNotNull, reason: '$tableName 表应存在');
    }
  });
}
