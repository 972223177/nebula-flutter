import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/context_compressor.dart';

/// ContextCompressor 纯函数测试。
///
/// 不调用真实 LLM：用空 stream 的 Fake ModelManager 替代，
/// 这样可验证 compressor 的"短路"逻辑（短列表不压缩、硬裁剪 fallback 等）。
class _FakeModelManager implements ModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    // 测试场景都不走 _softCompress（短列表 / 强制走硬裁剪路径）
    return const Stream<String>.empty();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

ContextCompressor newCompressor() => ContextCompressor(_FakeModelManager());

AssistantSessionMessage mkMsg(String content, {int idx = 0}) {
  return AssistantSessionMessage(
    id: 'm$idx',
    userId: 'u1',
    sessionId: 's1',
    role: AssistantMessageRole.user,
    content: content,
    createdAt: idx * 1000,
    tokenCount: 5,
  );
}

void main() {
  group('ContextCompressor 纯函数契约', () {
    test('消息列表足够短时应原样返回', () async {
      final compressor = newCompressor();
      final messages = List.generate(5, (i) => mkMsg('msg$i', idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 2048,
        systemPromptTokens: 100,
      );
      expect(result, same(messages), reason: '未压缩时返回原列表同一引用');
    });

    test('不应修改输入列表', () async {
      final compressor = newCompressor();
      final messages = List.generate(5, (i) => mkMsg('msg$i', idx: i));
      await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 2048,
        systemPromptTokens: 100,
      );
      expect(messages, hasLength(5));
      for (var i = 0; i < 5; i++) {
        expect(messages[i].content, 'msg$i');
      }
    });
  });

  group('ContextCompressor 硬裁剪 fallback', () {
    test('token 超大时应只保留最近 6 条（keepPairs=3）', () async {
      final compressor = newCompressor();
      // 用 'a' * 1000 让 token 估算超大
      final messages =
          List.generate(20, (i) => mkMsg('a' * 1000, idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1, // 必触发硬裁剪（不会触发 _softCompress 因为 estimated + 200 > maxTokens）
        systemPromptTokens: 0,
      );
      expect(result, hasLength(6));
      // 保留最近 6 条
      expect(result.last.content, 'a' * 1000);
      expect(result.first.content, 'a' * 1000);
      expect(result[5].id, 'm19');
    });

    test('硬裁剪保留下来的消息应包含最近 6 条', () async {
      final compressor = newCompressor();
      final messages = List.generate(20, (i) => mkMsg('m$i', idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1,
        systemPromptTokens: 0,
      );
      expect(result.map((m) => m.id), ['m14', 'm15', 'm16', 'm17', 'm18', 'm19']);
    });
  });

  group('ContextCompressor 返回纯数据', () {
    test('返回 List<AssistantSessionMessage> 不是 db 相关类型', () async {
      final compressor = newCompressor();
      final messages = List.generate(20, (i) => mkMsg('y' * 50, idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1,
        systemPromptTokens: 0,
      );
      expect(result, isA<List<AssistantSessionMessage>>());
      for (final m in result) {
        expect(m, isA<AssistantSessionMessage>());
      }
    });

    test('压缩后不修改原消息（返回新列表）', () async {
      final compressor = newCompressor();
      final messages = List.generate(20, (i) => mkMsg('z$i', idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1,
        systemPromptTokens: 0,
      );
      // 原 messages 仍然有 20 条
      expect(messages, hasLength(20));
      // 返回的 result 与 messages 是不同 List 实例
      expect(result, isNot(same(messages)));
    });
  });
}
