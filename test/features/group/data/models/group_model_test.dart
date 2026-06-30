import 'package:flutter_test/flutter_test.dart';
import 'package:fixnum/fixnum.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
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
      final model = GroupModel(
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
      final model = GroupModel(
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
        role: 'member',
        joinedAt: Int64(1000),
      );
      final model = GroupMemberModel.fromProto(proto);
      expect(model.uid, equals(42));
      expect(model.username, equals('user1'));
      expect(model.displayName, equals('Display User'));
      expect(model.role, equals('member'));
      expect(model.joinedAt, equals(1000));
      expect(model.display, equals('Display User'));
      expect(model.isOwner, isFalse);
    });

    test('fromProto 空 displayName 应回退 username', () {
      final proto = GroupMember(
        uid: Int64(1),
        username: 'user1',
        displayName: '',
        role: 'owner',
        joinedAt: Int64(0),
      );
      final model = GroupMemberModel.fromProto(proto);
      expect(model.displayName, isNull);
      expect(model.display, equals('user1'));
      expect(model.isOwner, isTrue);
    });
  });
}
