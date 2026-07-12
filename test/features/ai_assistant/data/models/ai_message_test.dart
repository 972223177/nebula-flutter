import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';

void main() {
  group('AiMessage', () {
    group('create factory', () {
      test('应正确创建 user 消息并估算 token', () {
        final msg = AiMessage.create(
          role: AiMessageRole.user,
          content: 'Hello',
        );

        expect(msg.role, equals(AiMessageRole.user));
        expect(msg.content, equals('Hello'));
        expect(msg.id.isNotEmpty, isTrue);
        expect(msg.createdAt, greaterThan(0));
        expect(msg.tokenCount, greaterThan(0));
      });

      test('应正确创建 assistant 消息', () {
        final msg = AiMessage.create(
          role: AiMessageRole.assistant,
          content: '你好世界',
        );

        expect(msg.role, equals(AiMessageRole.assistant));
        expect(msg.content, equals('你好世界'));
      });

      test('中文 token 估算值应大于同等长度英文', () {
        final chineseMsg =
            AiMessage.create(role: AiMessageRole.user, content: '你好世界');
        final englishMsg =
            AiMessage.create(role: AiMessageRole.user, content: 'HelloWorld');

        // 中文每个字符约 1.5 tokens（4*1.5=6），英文每个字符约 0.3 tokens（10*0.3=3）
        expect(chineseMsg.tokenCount, greaterThan(englishMsg.tokenCount));
      });

      test('应支持指定 createdAt', () {
        const testTimestamp = 1700000000000;
        final msg = AiMessage.create(
          role: AiMessageRole.user,
          content: 'test',
          createdAt: testTimestamp,
        );

        expect(msg.createdAt, equals(testTimestamp));
      });

      test('每条消息 id 应唯一', () {
        final msg1 = AiMessage.create(role: AiMessageRole.user, content: 'a');
        final msg2 = AiMessage.create(role: AiMessageRole.user, content: 'b');
        expect(msg1.id, isNot(equals(msg2.id)));
      });
    });

    group('JSON 序列化往返', () {
      test('toJson → fromJson 应完全一致', () {
        final orig = AiMessage.create(
          role: AiMessageRole.assistant,
          content: '这是 AI 的回复',
          createdAt: 1700000000000,
        );
        final restored = AiMessage.fromJson(orig.toJson());

        expect(restored.id, equals(orig.id));
        expect(restored.role, equals(orig.role));
        expect(restored.content, equals(orig.content));
        expect(restored.createdAt, equals(orig.createdAt));
        expect(restored.tokenCount, equals(orig.tokenCount));
      });

      test('fromJson 缺失字段应使用默认值', () {
        final restored = AiMessage.fromJson({});

        expect(restored.id, equals(''));
        expect(restored.role, equals(AiMessageRole.user));
        expect(restored.content, equals(''));
        expect(restored.createdAt, equals(0));
        expect(restored.tokenCount, equals(0));
      });

      test('fromJson 未知 role 应降级为 user', () {
        final restored = AiMessage.fromJson({
          'id': 'test-id',
          'role': 'unknown_role',
          'content': 'test',
          'createdAt': 1000,
        });

        expect(restored.role, equals(AiMessageRole.user));
      });
    });

    group('tokenCount 估算', () {
      test('空内容 tokenCount 应接近 0', () {
        const msg = AiMessage(
          id: 'test',
          role: AiMessageRole.user,
          content: '',
          createdAt: 0,
        );
        // tokenCount 在 factory 创建时估算，const 构造时默认为 0
        expect(msg.tokenCount, equals(0));
      });

      test('纯中文内容 tokenCount 应合理', () {
        final msg = AiMessage.create(
          role: AiMessageRole.user,
          content: '这是一个测试消息',
        );
        // 7 个中文字符 * 1.5 ≈ 11
        expect(msg.tokenCount, greaterThanOrEqualTo(10));
      });

      test('纯英文内容 tokenCount 应合理', () {
        final msg = AiMessage.create(
          role: AiMessageRole.user,
          content: 'This is a test message for token estimation',
        );
        // 41 个英文字符 * 0.3 ≈ 13
        expect(msg.tokenCount, greaterThanOrEqualTo(12));
      });

      test('中英混合内容应正确估算', () {
        final msg = AiMessage.create(
          role: AiMessageRole.user,
          content: 'Hello 你好 World 世界',
        );
        // 4 个中文 * 1.5 + 12 个英文 * 0.3 = 6 + 3.6 ≈ 10
        expect(msg.tokenCount, greaterThanOrEqualTo(8));
      });
    });

    group('system 角色消息', () {
      test('应正确创建 system 消息', () {
        final msg = AiMessage.create(
          role: AiMessageRole.system,
          content: '[压缩摘要] 用户之前聊了天气...',
        );

        expect(msg.role, equals(AiMessageRole.system));
        expect(msg.content, contains('天气'));
      });
    });
  });
}
