import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/core/utils/pinyin_first_char.dart';

/// 拼音分组排序工具。
///
/// 将好友列表按显示名拼音首字母分组（A-Z），非汉字归入 '#'。
/// 优先复用 [FriendModel.pinyin]（由 DAO 在写入时算好并持久化，性能项 B2），
/// 仅当该字段缺失（历史脏数据）时回退到运行时计算 [firstPinyinChar]，
/// 因此好友变更重算分组时不再逐条查表。
Map<String, List<FriendModel>> groupFriendsByPinyin(
    List<FriendModel> friends) {
  final grouped = <String, List<FriendModel>>{};

  for (final friend in friends) {
    final firstChar = _groupKeyFor(friend);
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

/// 取好友的分组键：复用持久化拼音首字母，缺失则回退运行时计算。
String _groupKeyFor(FriendModel friend) {
  final stored = friend.pinyin;
  if (stored != null && stored.isNotEmpty) {
    final c = stored[0].toUpperCase();
    if (RegExp(r'^[A-Z]$').hasMatch(c)) return c;
    return '#';
  }
  return firstPinyinChar(friend.display);
}
