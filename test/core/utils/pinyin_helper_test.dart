import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/utils/pinyin_helper.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';

void main() {
  group('groupFriendsByPinyin', () {
    test('汉字好友 应按拼音首字母分组', () {
      final friends = [
        const FriendModel(uid: 1, displayName: '张三'),
        const FriendModel(uid: 2, displayName: '李四'),
        const FriendModel(uid: 3, displayName: '王五'),
        const FriendModel(uid: 4, displayName: '赵六'),
      ];

      final result = groupFriendsByPinyin(friends);

      // 张 → Z, 李 → L, 王 → W, 赵 → Z
      expect(result.containsKey('Z'), isTrue);
      expect(result.containsKey('L'), isTrue);
      expect(result.containsKey('W'), isTrue);
      expect(result['Z']!.length, equals(2)); // 张三, 赵六
      expect(result['L']!.length, equals(1));
      expect(result['W']!.length, equals(1));
    });

    test('英文开头好友 应归入对应字母分组', () {
      final friends = [
        const FriendModel(uid: 1, displayName: 'Alice'),
        const FriendModel(uid: 2, displayName: 'Bob'),
        const FriendModel(uid: 3, displayName: 'Charlie'),
      ];

      final result = groupFriendsByPinyin(friends);

      expect(result.containsKey('A'), isTrue);
      expect(result.containsKey('B'), isTrue);
      expect(result.containsKey('C'), isTrue);
      expect(result['A']!.first.display, equals('Alice'));
    });

    test('非字母非汉字开头 应归入 # 分组', () {
      final friends = [
        const FriendModel(uid: 1, displayName: '123test'),
        const FriendModel(uid: 2, displayName: '@someone'),
        const FriendModel(uid: 3, displayName: '测试'),
      ];

      final result = groupFriendsByPinyin(friends);

      expect(result.containsKey('#'), isTrue);
      expect(result['#']!.length, equals(2));
      expect(result.containsKey('C'), isTrue); // 测试 → C
    });

    test('空列表 应返回空 Map', () {
      final result = groupFriendsByPinyin([]);
      expect(result, isEmpty);
    });

    test('# 分组应在排序最后', () {
      final friends = [
        const FriendModel(uid: 1, displayName: '123'),
        const FriendModel(uid: 2, displayName: 'Bob'),
        const FriendModel(uid: 3, displayName: 'Alice'),
      ];

      final result = groupFriendsByPinyin(friends);
      final keys = result.keys.toList();

      expect(keys.last, equals('#'));
    });

    test('分组内好友 应保持原顺序', () {
      final friends = [
        const FriendModel(uid: 1, displayName: '张三'),
        const FriendModel(uid: 2, displayName: '赵六'),
      ];

      final result = groupFriendsByPinyin(friends);
      final zGroup = result['Z']!;

      expect(zGroup[0].display, equals('张三'));
      expect(zGroup[1].display, equals('赵六'));
    });

    test('带 pinyin 字段 应直接复用而忽略 display 重算（B2 复用持久化值）', () {
      // 存储值与 display 首字母不一致（脏数据/人为场景），分组应跟随存储值，
      // 验证不再逐条查表、直接复用 friend.pinyin。
      final friends = [
        const FriendModel(uid: 1, displayName: '张三', pinyin: 'L'),
      ];

      final result = groupFriendsByPinyin(friends);

      expect(result.containsKey('L'), isTrue); // 复用 stored 'L'
      expect(result.containsKey('Z'), isFalse); // 不按 display 重算 'Z'
    });
  });
}
