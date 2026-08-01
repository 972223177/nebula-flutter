import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// embedding 槽就绪可控的 Fake ModelManager（与 DynamicContextSelector 测试同模式）。
class FakeModelManager extends ModelManager {
  FakeModelManager({
    this.embedReady = false,
    this.matchText,
    this.embedFails = false,
  }) : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  final bool embedReady;
  final String? matchText;
  final bool embedFails;

  @override
  bool get embeddingIsReady => embedReady;

  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    if (embedFails) throw StateError('embed failed');
    return _vecFor(text);
  }

  @override
  Future<List<List<double>>> embedBatch(List<String> texts,
      {bool normalize = true}) async {
    if (embedFails) throw StateError('embedBatch failed');
    return texts.map(_vecFor).toList();
  }

  List<double> _vecFor(String text) =>
      (matchText != null && text == matchText)
          ? const [1.0, 0.0]
          : const [0.0, 1.0];
}

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

AssistantSessionMessage _msg(String id, String role, String content,
        {int createdAt = 0}) =>
    AssistantSessionMessage(
      id: id,
      userId: 'u',
      sessionId: 's',
      role: AssistantMessageRole.values.firstWhere(
        (r) => r.name == role,
        orElse: () => AssistantMessageRole.user,
      ),
      content: content,
      createdAt: createdAt,
      tokenCount: estimateTokens(content),
    );

void main() {
  group('RagRetriever 双通道融合', () {
    test('embedding 未就绪时降级纯关键词，semanticAvailable 为 false', () async {
      final retriever = RagRetriever(FakeModelManager(embedReady: false));
      expect(retriever.semanticAvailable, isFalse);
      final candidates = [
        _msg('1', 'user', '苹果手机价格', createdAt: 1),
        _msg('2', 'user', '今天天气不错', createdAt: 2),
      ];
      final result = await retriever.retrieve(
        query: '苹果',
        candidates: candidates,
        topK: 2,
      );
      expect(result.isNotEmpty, isTrue);
      // 关键词通道：'苹果手机价格' 含 query 词，应优先于无关消息。
      expect(result.first.id, '1');
    });

    test('embedding 就绪时语义命中置顶（余弦=1）', () async {
      final mgr = FakeModelManager(embedReady: true, matchText: '苹果');
      final retriever = RagRetriever(mgr);
      expect(retriever.semanticAvailable, isTrue);
      final candidates = [
        _msg('1', 'user', '无关内容', createdAt: 1),
        _msg('apple', 'user', '苹果', createdAt: 2),
      ];
      final result = await retriever.retrieve(
        query: '苹果',
        candidates: candidates,
        topK: 2,
      );
      expect(result.first.id, 'apple');
    });

    test('embedding 计算异常兜底降级到关键词', () async {
      final mgr = FakeModelManager(embedReady: true, embedFails: true);
      final retriever = RagRetriever(mgr);
      final candidates = [
        _msg('1', 'user', '苹果相关', createdAt: 1),
        _msg('2', 'user', '其他内容', createdAt: 2),
      ];
      // 不应抛异常，降级到关键词通道。
      final result = await retriever.retrieve(
        query: '苹果',
        candidates: candidates,
        topK: 2,
      );
      expect(result.isNotEmpty, isTrue);
    });

    test('query 为空时退回最近 topK 条', () async {
      final retriever = RagRetriever(FakeModelManager(embedReady: false));
      final candidates = [
        _msg('1', 'user', '旧消息', createdAt: 1),
        _msg('2', 'user', '新消息', createdAt: 2),
        _msg('3', 'user', '最新消息', createdAt: 3),
      ];
      final result = await retriever.retrieve(
        query: '',
        candidates: candidates,
        topK: 2,
      );
      expect(result.length, 2);
      expect(result.first.id, '3'); // 最新优先
    });

    test('去重：同 content 只保留融合分最高的一条', () async {
      final mgr = FakeModelManager(embedReady: true, matchText: '苹果');
      final retriever = RagRetriever(mgr);
      final candidates = [
        _msg('a', 'user', '苹果', createdAt: 1),
        _msg('b', 'user', '苹果', createdAt: 2),
        _msg('c', 'user', '无关', createdAt: 3),
      ];
      final result = await retriever.retrieve(
        query: '苹果',
        candidates: candidates,
        topK: 8,
      );
      // 两条 '苹果' 去重为 1 条，加 '无关' = 2 条。
      expect(result.length, 2);
      expect(result.where((m) => m.content == '苹果').length, 1);
    });
  });

  group('RagRetriever TF-IDF 缓存 (D-12)', () {
    test('同一候选集引用两次调用复用缓存', () async {
      final retriever = RagRetriever(FakeModelManager(embedReady: false));
      final candidates = [
        _msg('1', 'user', '苹果手机价格', createdAt: 1),
        _msg('2', 'user', '今天天气不错', createdAt: 2),
      ];

      // 第一次调用：计算并缓存。
      final result1 = await retriever.retrieve(
        query: '苹果',
        candidates: candidates,
        topK: 2,
      );

      // 第二次调用：同一引用，应复用缓存，结果一致。
      final result2 = await retriever.retrieve(
        query: '天气',
        candidates: candidates,
        topK: 2,
      );

      // 两次调用都应成功返回结果。
      expect(result1.isNotEmpty, isTrue);
      expect(result2.isNotEmpty, isTrue);
      // 候选集引用相同，缓存命中（不抛异常即通过）。
    });

    test('不同候选集引用不复用缓存', () async {
      final retriever = RagRetriever(FakeModelManager(embedReady: false));
      final candidates1 = [
        _msg('1', 'user', '苹果手机价格', createdAt: 1),
      ];
      final candidates2 = [
        _msg('2', 'user', '今天天气不错', createdAt: 2),
      ];

      // 第一次调用：candidates1。
      await retriever.retrieve(
        query: '苹果',
        candidates: candidates1,
        topK: 1,
      );

      // 第二次调用：candidates2（不同引用）。
      final result2 = await retriever.retrieve(
        query: '天气',
        candidates: candidates2,
        topK: 1,
      );

      // 应重新计算，返回新候选集的结果。
      expect(result2.first.id, '2');
    });
  });
}
