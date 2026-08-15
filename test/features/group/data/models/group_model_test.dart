import 'package:flutter_test/flutter_test.dart';
import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/core/models/group_member_model.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/core/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart';

void main() {
  group('GroupModel', () {
    test('fromCreate 应正确映射字段', () {
      final resp = CreateGroupResp(
        conversationId: 'conv-1',
        name: 'test_group',
      );
      final model = GroupModel.fromCreate(resp, 100);
      expect(model.groupId, equals('conv-1'));
      expect(model.name, equals('test_group'));
      expect(model.ownerUid, equals(100));
      expect(model.memberCount, equals(0));
    });

    test('copyWith 应保持不可变性', () {
      final model = const GroupModel(
        groupId: 'g1',
        name: 'old',
        ownerUid: 1,
        createdAt: 1000,
      );
      final updated = model.copyWith(name: 'new');
      expect(model.name, equals('old'));
      expect(updated.name, equals('new'));
      expect(updated.groupId, equals('g1'));
      expect(updated.ownerUid, equals(1));
    });

    test('copyWith memberCount 应正确更新', () {
      final model = const GroupModel(
        groupId: 'g1',
        name: 'test',
        ownerUid: 1,
        createdAt: 1000,
        memberCount: 3,
      );
      final updated = model.copyWith(memberCount: 5);
      expect(updated.memberCount, equals(5));
    });
  });

  group('GroupMemberModel', () {
    test('fromProto 应正确映射 Proto 字段', () {
      final proto = GroupMember(
        uid: Int64(42),
        username: 'user1',
        displayName: 'Display User',
        role: GroupMemberRole.MEMBER,
        joinedAt: Int64(1000),
      );
      final model = GroupMemberModel.fromProto(proto, groupId: 'g1');
      expect(model.uid, equals(42));
      expect(model.groupId, equals('g1'));
      expect(model.username, equals('user1'));
      expect(model.displayName, equals('Display User'));
      expect(model.role, equals(GroupMemberRole.MEMBER));
      expect(model.joinedAt, equals(1000));
      expect(model.display, equals('Display User'));
      expect(model.isOwner, isFalse);
    });

    test('fromProto 空 displayName 应回退 username', () {
      final proto = GroupMember(
        uid: Int64(1),
        username: 'user1',
        displayName: '',
        role: GroupMemberRole.OWNER,
        joinedAt: Int64(0),
      );
      final model = GroupMemberModel.fromProto(proto, groupId: 'g1');
      expect(model.displayName, isNull);
      expect(model.groupId, equals('g1'));
      expect(model.display, equals('user1'));
      expect(model.isOwner, isTrue);
    });
  });

  group('enrichMembersWithUserInfo', () {
    GroupMemberModel mkMember(int uid, String username, String? display, String? avatar) {
      return GroupMemberModel(
        uid: uid,
        groupId: 'g1',
        username: username,
        displayName: display,
        avatarUrl: avatar,
        role: GroupMemberRole.MEMBER,
        joinedAt: 0,
      );
    }

    test('user_info 不存在 → 保留原 proto 字段', () async {
      final members = [mkMember(1, 'alice', 'Alice', 'avatar1')];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (_) async => null,
      );
      expect(enriched, hasLength(1));
      expect(enriched[0].displayName, equals('Alice'));
      expect(enriched[0].avatarUrl, equals('avatar1'));
    });

    test('user_info 存在且新 → 覆盖 proto 默认值', () async {
      final members = [mkMember(1, 'alice', 'Alice', 'avatar1')];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (_) async => const UserInfoModel(
          uid: 1,
          username: 'alice',
          displayName: 'Alice Updated',
          avatarUrl: 'avatar1-updated',
          updatedAt: 12345,
        ),
      );
      expect(enriched[0].displayName, equals('Alice Updated'));
      expect(enriched[0].avatarUrl, equals('avatar1-updated'));
    });

    test('user_info.displayName 为空 → 不覆盖 proto displayName', () async {
      final members = [mkMember(1, 'alice', 'Alice', 'avatar1')];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (_) async => const UserInfoModel(
          uid: 1,
          username: 'alice',
          displayName: null, // 空
          avatarUrl: 'avatar1-updated',
          updatedAt: 12345,
        ),
      );
      expect(enriched[0].displayName, equals('Alice')); // 保留 proto
      expect(enriched[0].avatarUrl, equals('avatar1-updated'));
    });

    test('user_info.avatarUrl 为空 → 不覆盖 proto avatarUrl', () async {
      final members = [mkMember(1, 'alice', 'Alice', 'avatar1')];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (_) async => const UserInfoModel(
          uid: 1,
          username: 'alice',
          displayName: 'Alice Updated',
          avatarUrl: null, // 空
          updatedAt: 12345,
        ),
      );
      expect(enriched[0].displayName, equals('Alice Updated'));
      expect(enriched[0].avatarUrl, equals('avatar1')); // 保留 proto
    });

    test('user_info.updatedAt = 0 (占位行) → 跳过 enrich', () async {
      final members = [mkMember(1, 'alice', 'Alice', 'avatar1')];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (_) async => const UserInfoModel(
          uid: 1,
          username: 'alice',
          displayName: 'Should Not Apply',
          avatarUrl: 'should-not-apply',
          updatedAt: 0, // 占位行
        ),
      );
      expect(enriched[0].displayName, equals('Alice'));
      expect(enriched[0].avatarUrl, equals('avatar1'));
    });

    test('user_info 字段与 proto 相同 → 返回原对象(指针相等)', () async {
      final members = [mkMember(1, 'alice', 'Alice', 'avatar1')];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (_) async => const UserInfoModel(
          uid: 1,
          username: 'alice',
          displayName: 'Alice', // 同 proto
          avatarUrl: 'avatar1', // 同 proto
          updatedAt: 12345,
        ),
      );
      expect(identical(enriched[0], members[0]), isTrue);
    });

    test('多成员 + 部分命中 user_info', () async {
      final members = [
        mkMember(1, 'alice', 'Alice', 'a1'),
        mkMember(2, 'bob', null, null),
        mkMember(3, 'carol', 'Carol', 'c1'),
      ];
      final enriched = await enrichMembersWithUserInfo(
        members,
        (uid) async {
          if (uid == 2) {
            return const UserInfoModel(
              uid: 2,
              username: 'bob',
              displayName: 'Bob Local',
              avatarUrl: 'b1',
              updatedAt: 999,
            );
          }
          return null;
        },
      );
      expect(enriched[0].displayName, equals('Alice')); // 未命中 → 原值
      expect(enriched[1].displayName, equals('Bob Local')); // 命中 → 覆盖
      expect(enriched[1].avatarUrl, equals('b1'));
      expect(enriched[2].displayName, equals('Carol')); // 未命中 → 原值
    });

    test('空成员列表 → 返回空', () async {
      final enriched = await enrichMembersWithUserInfo(
        const [],
        (_) async => null,
      );
      expect(enriched, isEmpty);
    });
  });
}
