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

    test('全量纳入精选上下文（非仅末条），currentInput 仅作意图备注', () {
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
      // currentInput 仅作为「我方意图方向」备注，明确不是回复对象。
      expect(userText, contains('上午九点怎么样'));
      expect(userText, contains('不是对方说的话'));
      // 含[对方]消息 → 指令要求以最近对方消息为底线、可结合最近三条。
      expect(userText, contains('[对方]的消息为回复对象'));
      expect(userText, contains('最近一条为底线'));
    });

    test('history 为空时仅含收尾指令（无转写块，无对方消息→延续话题）', () {
      final msgs = SmartReplyPrompts.buildReplyMessages(const [], null);
      expect(msgs.length, 2);
      // 空上下文不应出现转写行（带标签前缀的对话内容）。
      expect(msgs[1].content, isNot(contains('[我方] ')));
      expect(msgs[1].content, isNot(contains('[对方] ')));
      // 无对方消息 → 指令要求生成延续话题/开启聊天的主动消息，禁止针对我方作答。
      expect(msgs[1].content, contains('没有[对方]的消息'));
      expect(msgs[1].content, contains('不要针对[我方]的内容作答'));
    });

    test('仅含[我方]消息（无对方）时改为延续话题类主动消息，不自问自答', () {
      final history = [
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[我方] 你好，有什么可以帮助你'),
      ];
      final msgs = SmartReplyPrompts.buildReplyMessages(history, null);
      final userText = msgs[1].content;
      // 转写块进入。
      expect(userText, contains('[我方] 你好，有什么可以帮助你'));
      // 无[对方] → 指令要求延续话题/开启聊天，禁止针对我方自问自答。
      expect(userText, contains('没有[对方]的消息'));
      expect(userText, contains('不要针对[我方]的内容作答'));
      // 不应出现把 currentInput 当回复对象的锚点措辞。
      expect(userText, isNot(contains('为我生成 2-3 条合适的回复建议')));
    });

    test('有[对方]消息时以最近对方消息为底线（可结合最近三条）', () {
      final history = [
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[我方] 你好'),
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '[对方] 在吗，周末有空吗'),
      ];
      final msgs = SmartReplyPrompts.buildReplyMessages(history, null);
      final userText = msgs[1].content;
      expect(userText, contains('[对方]的消息为回复对象'));
      expect(userText, contains('最近一条为底线'));
    });

    test('system prompt 显式禁止角色错位与自问自答', () {
      expect(SmartReplyPrompts.replySystem, contains('不是对话参与者'));
      expect(SmartReplyPrompts.replySystem, contains('[我方]'));
      expect(SmartReplyPrompts.replySystem, contains('开头、独占一行'));
      // 回复锚点约束：必须以对方最近一条为底线，禁止把[我方]当回复对象。
      expect(SmartReplyPrompts.replySystem, contains('回复锚点'));
      expect(SmartReplyPrompts.replySystem, contains('自问自答'));
      // 换话题降级规则：只结合同一话题来回，换话题只咬住最近一条。
      expect(SmartReplyPrompts.replySystem, contains('换话题必须降级'));
      expect(SmartReplyPrompts.replySystem, contains('串味回复'));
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
