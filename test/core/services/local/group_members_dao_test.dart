import 'package:drift/native.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart' as proto;
import 'package:nebula_flutter/generated/nebula/group/group.pbenum.dart';

/// 验证 `GroupMembersDao` SSOT 行为(Phase 7 群信息完整 SSOT)。
///
/// 行为契约:
/// - `watchByGroup` 持续订阅该群成员,upsert/delete 触发 Stream 推送
/// - `replaceFromProto` 事务内整组替换(空时不写入,等价清空)
/// - `deleteByGroupAndUid` 删单条;`deleteByGroup` 清空整群
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async => await db.close());

  GroupMemberModel mkMember(int uid, String groupId, {String? display, GroupMemberRole role = GroupMemberRole.MEMBER}) {
    return GroupMemberModel(
      uid: uid,
      groupId: groupId,
      username: 'user$uid',
      displayName: display,
      role: role,
      joinedAt: uid * 1000,
      updatedAtMs: 0,
    );
  }

  test('upsert + watchByGroup 持续订阅', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(1, 'g1', display: 'Alice'));
    await dao.upsert(mkMember(2, 'g1', display: 'Bob'));
    await dao.upsert(mkMember(3, 'g2', display: 'Carol')); // 不同群,不进 g1 stream

    final list = await dao.watchByGroup('g1').firstWhere((rows) => rows.length == 2);
    expect(list, hasLength(2));
    expect(list.map((m) => m.uid).toSet(), equals({1, 2}));
    expect(list.map((m) => m.displayName).toSet(), equals({'Alice', 'Bob'}));
  });

  test('upsert 同 (groupId,uid) → 覆盖', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(1, 'g1', display: 'Alice v1'));
    await dao.upsert(mkMember(1, 'g1', display: 'Alice v2'));
    final row = await dao.findByGroupAndUid('g1', 1);
    expect(row!.displayName, equals('Alice v2'));
  });

  test('watchByGroup 按 joinedAt 升序', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(30, 'g1')); // joinedAt=30000
    await dao.upsert(mkMember(10, 'g1')); // joinedAt=10000
    await dao.upsert(mkMember(20, 'g1')); // joinedAt=20000

    final list = await dao.watchByGroup('g1').firstWhere((rows) => rows.length == 3);
    expect(list.map((m) => m.uid).toList(), equals([10, 20, 30]));
  });

  test('deleteByGroupAndUid 删单条', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(1, 'g1'));
    await dao.upsert(mkMember(2, 'g1'));
    final removed = await dao.deleteByGroupAndUid('g1', 1);
    expect(removed, equals(1));
    expect(await dao.findByGroupAndUid('g1', 1), isNull);
    expect(await dao.findByGroupAndUid('g1', 2), isNotNull);
  });

  test('deleteByGroup 清空整群', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(1, 'g1'));
    await dao.upsert(mkMember(2, 'g1'));
    await dao.upsert(mkMember(3, 'g2')); // 不同群,保留
    final removed = await dao.deleteByGroup('g1');
    expect(removed, equals(2));
    final g1List = await dao.watchByGroup('g1').first;
    expect(g1List, isEmpty);
    final g2List = await dao.watchByGroup('g2').first;
    expect(g2List, hasLength(1));
  });

  test('replaceFromProto 整组替换(事务内 delete + batch insert)', () async {
    final dao = db.groupMembersDao;
    // 预置旧成员
    await dao.upsert(mkMember(1, 'g1', display: 'Old Alice'));
    await dao.upsert(mkMember(2, 'g1', display: 'Old Bob'));

    // 替换为新成员(1,3,无 2)
    final resp = GroupMembersResp(members: [
      proto.GroupMember(
        uid: Int64(1),
        username: 'alice',
        displayName: 'Alice Fresh',
        role: GroupMemberRole.MEMBER,
        joinedAt: Int64(0),
      ),
      proto.GroupMember(
        uid: Int64(3),
        username: 'carol',
        displayName: 'Carol',
        role: GroupMemberRole.ADMIN,
        joinedAt: Int64(0),
      ),
    ]);
    await dao.replaceFromProto('g1', resp, updatedAtMs: 9999);

    final list = await dao.watchByGroup('g1').firstWhere((rows) => rows.length == 2);
    expect(list.map((m) => m.uid).toSet(), equals({1, 3}));
    expect(list.firstWhere((m) => m.uid == 1).displayName, equals('Alice Fresh'));
    expect(list.firstWhere((m) => m.uid == 3).role, equals(GroupMemberRole.ADMIN));
    expect(list.firstWhere((m) => m.uid == 1).updatedAtMs, equals(9999));
  });

  test('replaceFromProto 空成员列表 → 清空', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(1, 'g1'));
    await dao.upsert(mkMember(2, 'g1'));
    await dao.replaceFromProto('g1', GroupMembersResp(), updatedAtMs: 0);
    final list = await dao.watchByGroup('g1').first;
    expect(list, isEmpty);
  });

  test('watchByGroup stream 在 upsert 后推送新一帧', () async {
    final dao = db.groupMembersDao;
    final stream = dao.watchByGroup('g1');
    // 预热:先取一帧(空)
    final initial = await stream.first;
    expect(initial, isEmpty);
    // 写入后等待推送
    await dao.upsert(mkMember(1, 'g1', display: 'Alice'));
    final after = await stream.firstWhere((rows) => rows.isNotEmpty);
    expect(after, hasLength(1));
    expect(after.first.displayName, equals('Alice'));
  });

  test('findByGroupAndUid 跨群隔离(同 uid 不同 groupId 视为不同行)', () async {
    final dao = db.groupMembersDao;
    await dao.upsert(mkMember(1, 'g1', display: 'Alice G1'));
    await dao.upsert(mkMember(1, 'g2', display: 'Alice G2'));
    expect((await dao.findByGroupAndUid('g1', 1))!.displayName, equals('Alice G1'));
    expect((await dao.findByGroupAndUid('g2', 1))!.displayName, equals('Alice G2'));
  });
}
