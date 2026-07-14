import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/features/ai/data/prompts.dart';

void main() {
  group('buildReplyMessages（上下文回复）', () {
    test('返回 system + 单条 user（助手角色与对话解耦）', () {
      final msgs = SmartReplyPrompts.buildReplyMessages(
        [
          const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[我方] 在吗'),
        ],
        null,
      );
      expect(msgs.length, 2);
      expect(msgs[0].role, LlamaChatRole.system);
      expect(msgs[1].role, LlamaChatRole.user);
    });

    test('全量纳入精选上下文（非仅末条），currentInput 作为锚点', () {
      final history = [
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[我方] 周末去爬山吗'),
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[对方] 好啊，几点'),
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[我方] 上午吧'),
      ];
      final msgs = SmartReplyPrompts.buildReplyMessages(history, '上午九点怎么样');
      final userText = msgs[1].content;
      // 三条上下文全部进入（验证历史截断漏洞已修复）。
      expect(userText, contains('[我方] 周末去爬山吗'));
      expect(userText, contains('[对方] 好啊，几点'));
      expect(userText, contains('[我方] 上午吧'));
      // currentInput 作为收尾指令锚点。
      expect(userText, contains('上午九点怎么样'));
      expect(userText, contains('生成 2-3 条'));
    });

    test('history 为空时仅含收尾指令（无转写块）', () {
      final msgs = SmartReplyPrompts.buildReplyMessages(const [], null);
      expect(msgs.length, 2);
      expect(msgs[1].content, contains('请结合上面的对话'));
      // 空上下文不应出现转写分隔符。
      expect(msgs[1].content, isNot(contains('\n')));
    });

    test('system prompt 显式禁止角色错位与编造', () {
      expect(SmartReplyPrompts.replySystem, contains('不是对话参与者'));
      expect(SmartReplyPrompts.replySystem, contains('[我方]'));
      expect(SmartReplyPrompts.replySystem, contains('"- "'));
    });
  });

  group('buildPolishMessages（输入润色）', () {
    test('返回单条 user 消息，含风格指令与 <R> 包裹约定', () {
      final msgs = SmartReplyPrompts.buildPolishMessages(
        '使用更正式、得体的书面语',
        '周末去爬山不',
      );
      expect(msgs.length, 1);
      expect(msgs[0].role, LlamaChatRole.user);
      final text = msgs[0].content;
      expect(text, contains('使用更正式、得体的书面语'));
      expect(text, contains('<R>'));
      expect(text, contains('周末去爬山不'));
      expect(text, contains('【示例】'));
    });

    test('不同风格指令均进入 prompt', () {
      final formal =
          SmartReplyPrompts.buildPolishMessages('使用更正式、得体的书面语', 'x').single.content;
      final concise =
          SmartReplyPrompts.buildPolishMessages('表达更简洁、精炼', 'x').single.content;
      expect(formal, contains('更正式'));
      expect(concise, contains('更简洁'));
    });
  });
}
