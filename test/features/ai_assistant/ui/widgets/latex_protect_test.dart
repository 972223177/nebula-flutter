import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/ui/widgets/latex_protect.dart';

void main() {
  group('protectLatex (方案 B：LaTeX 反斜杠保护)', () {
    test('保护行内数学片段内单反斜杠（frac → 双反斜杠）', () {
      const input = r'概率为 $\frac{4}{9}$';
      final out = protectLatex(input);
      expect(out, contains(r'$\\frac{4}{9}$'),
          reason: 'frac 中的单反斜杠应被替换为双反斜杠，避免 markdown 转义吃掉');
    });

    test('保护块级数学片段', () {
      const input = r'公式：$$\frac{a}{b} + \sqrt{x}$$';
      final out = protectLatex(input);
      expect(out, contains(r'$\\frac{a}{b} + \\sqrt{x}$'),
          reason: '块级公式内多个反斜杠命令都应被保护');
    });

    test('无数学片段的纯文本不受影响', () {
      const input = '这个概率是 4/9，约 44.4%。';
      expect(protectLatex(input), input,
          reason: '无数学片段时不改动原文本');
    });

    test('非数学片段内的反斜杠不受影响（不误伤 markdown 转义）', () {
      const input = r'这是 \* 强调 \_ 下划线'; // markdown 转义，非数学片段
      expect(protectLatex(input), input,
          reason: '仅在数学片段内保护反斜杠，不触碰普通 markdown 转义');
    });

    test('空字符串原样返回', () {
      expect(protectLatex(''), '');
    });
  });
}
