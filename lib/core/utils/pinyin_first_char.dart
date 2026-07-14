import 'package:lpinyin/lpinyin.dart';

/// 字符串首字符 → 拼音首字母（大写）的进程内缓存。
///
/// 中文好友首字重复率极高（王/李/张/刘…），缓存后实际查表次数
/// 趋近于「去重后的首字符数」（几十次封顶），与好友列表规模无关
/// （性能项 B2）。[Map] 以首字符为键，命中后不再调用 [PinyinHelper]。
final Map<String, String> _firstCharCache = {};

/// 取字符串首字符的拼音首字母（大写 A-Z），非汉字/空返回 '#'。
///
/// - 汉字：经 [PinyinHelper.getShortPinyin] 取首字母并大写；
/// - 字母：直接大写；
/// - 数字/符号/emoji 等：归入 '#'。
///
/// 结果按首字符缓存（[memoization]），重复调用零查表开销。
String firstPinyinChar(String text) {
  if (text.isEmpty) return '#';
  final first = text[0];
  final cached = _firstCharCache[first];
  if (cached != null) return cached;

  final rune = first.codeUnitAt(0);
  final String result;
  if (rune < 0x4E00 || rune > 0x9FFF) {
    // 非汉字：字母首字母大写，其余归入 '#'
    result = RegExp(r'^[a-zA-Z]$').hasMatch(first) ? first.toUpperCase() : '#';
  } else {
    final pinyin = PinyinHelper.getShortPinyin(first);
    result = pinyin.isEmpty ? '#' : pinyin[0].toUpperCase();
  }

  _firstCharCache[first] = result;
  return result;
}
