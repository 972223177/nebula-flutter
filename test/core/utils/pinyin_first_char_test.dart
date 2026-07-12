import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/utils/pinyin_first_char.dart';

void main() {
  group('firstPinyinChar', () {
    test('汉字 应返回拼音首字母大写', () {
      expect(firstPinyinChar('张三'), equals('Z'));
      expect(firstPinyinChar('李四'), equals('L'));
      expect(firstPinyinChar('王'), equals('W'));
    });

    test('英文字母 应返回大写首字母', () {
      expect(firstPinyinChar('alice'), equals('A'));
      expect(firstPinyinChar('Bob'), equals('B'));
    });

    test('数字/符号/emoji 等非汉字 应返回 #', () {
      expect(firstPinyinChar('123'), equals('#'));
      expect(firstPinyinChar('@user'), equals('#'));
      expect(firstPinyinChar('😀'), equals('#'));
    });

    test('空字符串 应返回 #', () {
      expect(firstPinyinChar(''), equals('#'));
    });

    test('相同首字符 应命中缓存且结果一致（memoization 不变量）', () {
      // 多次调用同一首字符结果稳定，且缓存后不依赖运行时查表次数
      expect(firstPinyinChar('张'), equals('Z'));
      expect(firstPinyinChar('张伟'), equals('Z'));
      expect(firstPinyinChar('张'), equals(firstPinyinChar('张伟')));
    });
  });
}
