import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';

void main() {
  group('CharacterRole', () {
    group('JSON 序列化往返', () {
      test('toJson → fromJson 应完全一致', () {
        const orig = CharacterRole(
          id: 'test-role-1',
          name: '测试角色',
          icon: '🤖',
          description: '这是一个测试角色',
          systemPrompt: '你是一个测试助手',
          isBuiltin: false,
          maxTokens: 4096,
        );
        final restored = CharacterRole.fromJson(orig.toJson());

        expect(restored.id, equals('test-role-1'));
        expect(restored.name, equals('测试角色'));
        expect(restored.icon, equals('🤖'));
        expect(restored.description, equals('这是一个测试角色'));
        expect(restored.systemPrompt, equals('你是一个测试助手'));
        expect(restored.isBuiltin, isFalse);
        expect(restored.maxTokens, equals(4096));
      });

      test('内置角色应保持 isBuiltin = true', () {
        const builtin = CharacterRole(
          id: 'builtin_default',
          name: '默认',
          icon: '🤖',
          description: '友好助手',
          systemPrompt: '你是友好的聊天伙伴',
          isBuiltin: true,
        );
        final restored = CharacterRole.fromJson(builtin.toJson());

        expect(restored.isBuiltin, isTrue);
      });

      test('fromJson 缺失字段应使用默认值', () {
        final restored = CharacterRole.fromJson({
          'id': 'minimal',
          'name': '最小角色',
        });

        expect(restored.id, equals('minimal'));
        expect(restored.name, equals('最小角色'));
        expect(restored.icon, equals('🤖'));
        expect(restored.description, equals(''));
        expect(restored.systemPrompt, equals(''));
        expect(restored.isBuiltin, isFalse);
        expect(restored.maxTokens, equals(2048));
      });

      test('fromJson 空 map 应使用全默认值', () {
        final restored = CharacterRole.fromJson({});

        expect(restored.id, equals(''));
        expect(restored.name, equals(''));
        expect(restored.icon, equals('🤖'));
        expect(restored.isBuiltin, isFalse);
        expect(restored.maxTokens, equals(2048));
      });
    });

    group('maxTokens 默认值', () {
      test('未指定 maxTokens 应默认为 2048', () {
        const role = CharacterRole(
          id: 'test',
          name: 'test',
          icon: '🤖',
          description: '',
          systemPrompt: '',
        );

        expect(role.maxTokens, equals(2048));
      });

      test('自定义 maxTokens 应正确存储', () {
        const role = CharacterRole(
          id: 'test',
          name: 'test',
          icon: '🤖',
          description: '',
          systemPrompt: '',
          maxTokens: 8192,
        );

        expect(role.maxTokens, equals(8192));
      });
    });
  });
}
