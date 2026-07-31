import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';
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

    group('buildContext', () {
      test('应输出 system 消息 + 用户/助手消息', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        final messages = [
          AiMessage.create(role: AiMessageRole.user, content: '你好'),
          AiMessage.create(role: AiMessageRole.assistant, content: '你好！有什么可以帮你的？'),
        ];

        final context = builder.buildContext(
          messages: messages,
          character: character,
        );

        expect(context.length, greaterThanOrEqualTo(3));
        // 第一条是 system
        expect(context.first.role.name, equals('system'));
        expect(context.first.content, contains('角色设定'));
      });

      test('系统消息应跳过不输出', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        final messages = [
          AiMessage.create(role: AiMessageRole.system, content: '[摘要] 历史对话'),
          AiMessage.create(role: AiMessageRole.user, content: '继续话题'),
        ];

        final context = builder.buildContext(
          messages: messages,
          character: character,
        );

        // 确认 system 消息未被追加到上下文（只有角色 system prompt）
        final systemMessages =
            context.where((m) => m.role.name == 'system').toList();
        expect(systemMessages.length, equals(1)); // 只有角色的 system prompt
      });

      test('user 消息应包裹在 user_query 标签内', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        final messages = [
          AiMessage.create(role: AiMessageRole.user, content: '测试消息'),
        ];

        final context = builder.buildContext(
          messages: messages,
          character: character,
        );

        final userMsg =
            context.where((m) => m.role.name == 'user').toList();
        expect(userMsg, isNotEmpty);
        expect(userMsg.first.content, contains('<user_query>'));
        expect(userMsg.first.content, contains('</user_query>'));
        expect(userMsg.first.content, contains('测试消息'));
      });

      test('有 injectedContent 时应追加额外的 system 消息', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        const weatherResult = '北京当前晴，25°C';

        final context = builder.buildContext(
          messages: [],
          character: character,
          injectedContent: weatherResult,
        );

        final systems =
            context.where((m) => m.role.name == 'system').toList();
        expect(systems.length, equals(2));
        expect(systems[1].content, equals('北京当前晴，25°C'));
      });

      test('injectedContent 为空时不应追加额外 system 消息', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        final context = builder.buildContext(
          messages: [],
          character: character,
          injectedContent: '',
        );

        final systems =
            context.where((m) => m.role.name == 'system').toList();
        expect(systems.length, equals(1));
      });

      test('空消息列表应只输出 system prompt', () {
        const character = CharacterRole(
          id: 'test',
          name: 'Test',
          icon: '🤖',
          description: '',
          systemPrompt: '角色设定',
        );

        final context = builder.buildContext(
          messages: [],
          character: character,
        );

        expect(context.length, equals(1));
        expect(context.first.role.name, equals('system'));
      });
    });
  });
}
