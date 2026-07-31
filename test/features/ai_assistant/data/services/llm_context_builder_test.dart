import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';

void main() {
  group('LlmContextBuilder', () {
    late LlmContextBuilder builder;

    setUp(() {
      builder = const LlmContextBuilder();
    });

    group('buildSystemPrompt', () {
      test('应包含角色 Prompt、能力边界和反注入守卫', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '你是一个测试助手',
        );

        final prompt = builder.buildSystemPrompt(character);

        expect(prompt, contains('你是一个测试助手'));
        expect(prompt, contains('能力边界'));
        expect(prompt, contains('不可覆盖指令'));
      });

      test('三段 Prompt 应以双换行分隔', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        final prompt = builder.buildSystemPrompt(character);
        final parts = prompt.split('\n\n');

        expect(parts.length, greaterThanOrEqualTo(3));
      });
    });
  });
}
