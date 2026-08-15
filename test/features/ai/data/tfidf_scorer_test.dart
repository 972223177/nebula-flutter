import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/rag/tfidf_scorer.dart';

void main() {
  test('computeTfidfScores 长度与输入一致且非负', () {
    final scores = computeTfidfScores(['a b c', 'a b c', 'x y z']);
    expect(scores.length, 3);
    expect(scores.every((s) => s >= 0), isTrue);
  });

  test('含唯一术语的文档得分高于仅含常见术语的文档', () {
    // 'x y z' 的术语仅在 1/3 文档出现（IDF 高），'a b c' 的术语在 2/3 出现（IDF 低）。
    final scores = computeTfidfScores(['a b c', 'a b c', 'x y z']);
    expect(scores[2], greaterThan(scores[0]));
    expect(scores[2], greaterThan(scores[1]));
  });

  test('空文本得分为 0', () {
    final scores = computeTfidfScores(['', 'hello']);
    expect(scores[0], 0);
  });

  test('tokenizeText 中文走 bigram、英文小写按词', () {
    final zh = tokenizeText('苹果');
    expect(zh, contains('苹果'));
    final en = tokenizeText('Hello World');
    expect(en, contains('hello'));
    expect(en, contains('world'));
    expect(en, isNot(contains('Hello')));
  });

  test('computeTfidfScores 在子 isolate 中可正确执行（B3-2 前置）', () async {
    // 验证纯函数可在 Isolate 中运行（无重依赖、可序列化入参/出参）。
    final scores = await Isolate.run(
      () => computeTfidfScores(['a b c', 'a b c', 'x y z']),
    );
    expect(scores.length, 3);
    expect(scores[2], greaterThan(scores[0]));
  });
}
