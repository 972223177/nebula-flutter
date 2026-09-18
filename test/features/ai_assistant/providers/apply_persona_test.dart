import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';

/// 「人格就地应用」纯函数单测（批次②：notifier 常驻后切角色不再 invalidate
/// 重载历史，改为把新人格就地写入当前 state）。
///
/// 契约：
/// - 有 character 的状态：只换 character，sessionId / messages / 错误信息保留；
/// - 欢迎态：人物文案 + 推荐问题随人格更新；
/// - 无 character 的状态（Restoring/ModelLoading）：原样返回。
void main() {
  const personaA = AssistantPersona(
    id: 'a',
    userId: '0',
    name: '角色 A',
    avatarEmoji: '🅰️',
    createdAt: 0,
  );
  const personaB = AssistantPersona(
    id: 'b',
    userId: '0',
    name: '角色 B',
    avatarEmoji: '🅱️',
    createdAt: 0,
  );

  const msg = AssistantSessionMessage(
    id: 'm1',
    userId: '0',
    sessionId: 's1',
    role: AssistantMessageRole.user,
    content: '你好',
    createdAt: 1,
  );

  group('applyPersonaToState', () {
    test('AiReady：换 character，保留 sessionId 与 messages', () {
      const before = AiReady(
        sessionId: 's1',
        messages: [msg],
        character: personaA,
      );

      final after =
          AIAssistantNotifier.applyPersonaToState(before, personaB) as AiReady;

      expect(after.character.id, 'b');
      expect(after.sessionId, 's1', reason: '会话不随人格切换');
      expect(after.messages, same(before.messages),
          reason: '消息列表应原样保留（不重载历史）');
    });

    test('AiGenerating：生成中切人格不丢会话与消息', () {
      const before = AiGenerating(
        sessionId: 's1',
        messages: [msg],
        character: personaA,
      );

      final after = AIAssistantNotifier.applyPersonaToState(before, personaB)
          as AiGenerating;

      expect(after.character.id, 'b');
      expect(after.messages, same(before.messages));
    });

    test('AiError：保留错误信息与引导动作，仅换 character', () {
      const before = AiError(
        sessionId: 's1',
        messages: [msg],
        errorMessage: '模型未就绪',
        character: personaA,
        guide: AiErrorGuide.goToModelSetup,
      );

      final after =
          AIAssistantNotifier.applyPersonaToState(before, personaB) as AiError;

      expect(after.character.id, 'b');
      expect(after.errorMessage, '模型未就绪');
      expect(after.guide, AiErrorGuide.goToModelSetup);
      expect(after.messages, same(before.messages));
    });

    test('AiWelcome：人物文案随人格更新（推荐问题同步刷新）', () {
      const before = AiWelcome(
        sessionId: 's1',
        characterName: '角色 A',
        characterEmoji: '🅰️',
        suggestedQuestions: ['A 的问题'],
      );

      final after = AIAssistantNotifier.applyPersonaToState(before, personaB)
          as AiWelcome;

      expect(after.characterName, '角色 B');
      expect(after.characterEmoji, '🅱️');
      expect(after.suggestedQuestions, isNot(equals(['A 的问题'])),
          reason: '推荐问题应按新人格名重新生成');
    });

    test('AiRestoring（无 character 字段）：原样返回', () {
      const before = AiRestoring();

      final after = AIAssistantNotifier.applyPersonaToState(before, personaB);

      expect(identical(after, before), isTrue,
          reason: '恢复中状态无 character，不应被改写');
    });
  });
}
