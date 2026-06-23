import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart';

void main() {
  group('GroupMemberModel', () {
    test('fromProto 应正确映射 GroupMember 字段', () {
      final proto = GroupMember(
        uid: Int64(100),
        username: 'alice',
        displayName: 'Alice Wang',
        avatarUrl: 'https://example.com/avatar',
        role: 'owner',
        joinedAt: Int64(5000),
      );
      final model = GroupMemberModel.fromProto(proto);
      expect(model.uid, equals(100));
      expect(model.username, equals('alice'));
      expect(model.displayName, equals('Alice Wang'));
      expect(model.avatarUrl, equals('https://example.com/avatar'));
      expect(model.role, equals('owner'));
      expect(model.joinedAt, equals(5000));
    });

    test('display 应优先 displayName', () {
      final m = GroupMemberModel(uid: 1, username: 'u1', displayName: 'User1', joinedAt: 0);
      expect(m.display, equals('User1'));
    });

    test('display 应 fallback 到 username', () {
      final m = GroupMemberModel(uid: 1, username: 'u1', joinedAt: 0);
      expect(m.display, equals('u1'));
    });

    test('isOwner 应在 role=owner 时返回 true', () {
      final owner = GroupMemberModel(uid: 1, username: 'a', role: 'owner', joinedAt: 0);
      final member = GroupMemberModel(uid: 2, username: 'b', role: 'member', joinedAt: 0);
      expect(owner.isOwner, isTrue);
      expect(member.isOwner, isFalse);
    });
  });

  group('GroupModel', () {
    test('fromCreate 应正确映射 CreateGroupResp', () {
      final resp = CreateGroupResp(conversationId: 'g1', name: '测试群');
      final model = GroupModel.fromCreate(resp, 42);
      expect(model.groupId, equals('g1'));
      expect(model.name, equals('测试群'));
      expect(model.ownerUid, equals(42));
      expect(model.memberCount, equals(0));
    });

    test('copyWith 应不可变更新指定字段', () {
      final orig = GroupModel(groupId: 'g1', name: 'Old', ownerUid: 1, createdAt: 1000);
      final updated = orig.copyWith(name: 'New', memberCount: 5);
      expect(orig.name, equals('Old'));
      expect(updated.name, equals('New'));
      expect(updated.memberCount, equals(5));
      expect(updated.groupId, equals('g1'));
    });
  });
}
