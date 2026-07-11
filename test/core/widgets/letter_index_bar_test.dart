import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/letter_index_bar.dart';

/// 构造索引条并取出实例，便于直接验证命中算法 `letterAt`。
LetterIndexBar _bar(List<String> letters) => LetterIndexBar(
      letters: letters,
      onLetterChanged: (_) {},
    );

void main() {
  group('LetterIndexBar.letterAt', () {
    test('应 按均分高度命中对应字母（点 A 不跳到 C）', () {
      // barH=300, 3 个字母 → itemH=100
      final bar = _bar(['A', 'B', 'C']);
      expect(bar.letterAt(0, 300), 'A'); // 顶部
      expect(bar.letterAt(50, 300), 'A'); // 第一个 item 内
      expect(bar.letterAt(100, 300), 'B'); // 第二个 item 起点
      expect(bar.letterAt(199, 300), 'B');
      expect(bar.letterAt(200, 300), 'C');
      expect(bar.letterAt(299, 300), 'C'); // 底部
    });

    test('应 把越界落点 clamp 到首尾字母', () {
      final bar = _bar(['A', 'B', 'C']);
      expect(bar.letterAt(-50, 300), 'A'); // 负 → A
      expect(bar.letterAt(9999, 300), 'C'); // 超出 → C
    });

    test('应 在空列表时返回 null', () {
      final bar = _bar(const []);
      expect(bar.letterAt(10, 300), isNull);
      expect(bar.letterAt(10, 0), isNull); // barH<=0 安全
    });

    test('应 对单字母始终命中唯一项', () {
      final bar = _bar(['Z']);
      expect(bar.letterAt(0, 200), 'Z');
      expect(bar.letterAt(199, 200), 'Z');
    });
  });

  group('LetterIndexBar 渲染', () {
    testWidgets('应 在 26 个字母下均分渲染且屏幕无溢出', (tester) async {
      final letters = List.generate(
        26,
        (i) => String.fromCharCode(65 + i),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 520,
              child: LetterIndexBar(
                letters: letters,
                onLetterChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      // 26 个字母 item 均分渲染，不溢出（FittedBox 自适应）。
      expect(find.text('A'), findsOneWidget);
      expect(find.text('Z'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
