import 'package:lpinyin/lpinyin.dart';

import '../../features/contact/data/models/friend_model.dart';

/// 拼音分组排序工具。
///
/// 将好友列表按显示名拼音首字母分组（A-Z），非汉字归入 '#'。
Map<String, List<FriendModel>> groupFriendsByPinyin(
    List<FriendModel> friends) {
  final grouped = <String, List<FriendModel>>{};

  for (final friend in friends) {
    final firstChar = _firstPinyinChar(friend.display);
    grouped.putIfAbsent(firstChar, () => []).add(friend);
  }

  // 排序：A-Z 在前，# 在最后
  final sorted = <String, List<FriendModel>>{};
  final keys = grouped.keys.toList()..sort((a, b) {
      if (a == '#') return 1;
      if (b == '#') return -1;
      return a.compareTo(b);
    });
  for (final key in keys) {
    sorted[key] = grouped[key]!;
  }
  return sorted;
}

/// 取字符串首字符的拼音首字母（大写），非汉字返回 '#'。
String _firstPinyinChar(String text) {
  if (text.isEmpty) return '#';
  final first = text[0];
  // 汉字范围：CJK 统一表意文字
  final rune = first.codeUnitAt(0);
  if (rune < 0x4E00 || rune > 0x9FFF) {
    // 非汉字：字母/数字首字母大写，其余返回 '#'
    if (RegExp(r'^[a-zA-Z]$').hasMatch(first)) return first.toUpperCase();
    return '#';
  }
  final pinyin = PinyinHelper.getShortPinyin(first);
  if (pinyin.isEmpty) return '#';
  return pinyin[0].toUpperCase();
}
