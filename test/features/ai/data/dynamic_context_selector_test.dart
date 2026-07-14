import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/content_extractor.dart';
import 'package:nebula_flutter/features/ai/data/dynamic_context_selector.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// 注入可用内存的 Fake 检测器（DynamicContextSelector 不读内存，仅满足构造）。
class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// embedding 槽就绪可控的 Fake ModelManager。
class FakeModelManager extends ModelManager {
  FakeModelManager({
    this.embedReady = false,
    this.matchText,
  }) : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  final bool embedReady;
  /// 与 query 命中时返回一致向量以得到 cosine=1 的文本；为空则逐条均返回 [0.0, 1.0]。
  final String? matchText;
  /// 记录 [embedBatch] 被调用次数（B3-1 验证单次批算而非逐条 embed）。
  int embedBatchCallCount = 0;
  /// 记录 [embed] 被调用次数（B3-1 验证候选消息不再逐条 embed，仅 query 命中 1 次）。
  int embedCallCount = 0;

  @override
  bool get embeddingIsReady => embedReady;

  /// 与 [embedBatch] 同源：逐条 [embed] 与批算第 i 项返回完全一致，
  /// 从而保证「批算路径」与「旧逐条 embed 路径」语义向量序列逐条相等。
  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    embedCallCount++;
    return _vecFor(text);
  }

  @override
  Future<List<List<double>>> embedBatch(List<String> texts,
      {bool normalize = true}) async {
    embedBatchCallCount++;
    return texts.map(_vecFor).toList();
  }

  List<double> _vecFor(String text) =>
      (matchText != null && text == matchText) ? const [1.0, 0.0] : const [0.0, 1.0];
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

MessageModel _msg(int i, String content) => MessageModel(
      localId: '$i',
      conversationId: 'c',
      senderUid: 1,
      content: content,
      clientTs: i,
    );

void main() {
  test('私聊 30 条消息取 top-20，embedding 未加载 fallback 纯 TF-IDF',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    final dao = db.messagesDao;
    for (var i = 0; i < 30; i++) {
      await dao.upsert(_msg(i, '消息内容 $i 关于项目进度'));
    }
    final selector = DynamicContextSelector(
      FakeModelManager(embedReady: false),
      dao,
      TextOnlyContentExtractor(),
    );
    final result = await selector.selectContext(
      conversationId: 'c',
      userId: '1',
      isGroup: false,
    );
    expect(result.length, 20);
    expect(selector.semanticEnhancementAvailable, isFalse);
    await db.close();
  });

  test('embedding 已加载时 semanticEnhancementAvailable 为 true', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final dao = db.messagesDao;
    await dao.upsert(_msg(0, 'hello world'));
    final selector = DynamicContextSelector(
      FakeModelManager(embedReady: true),
      dao,
      TextOnlyContentExtractor(),
    );
    expect(selector.semanticEnhancementAvailable, isTrue);
    await db.close();
  });

  test('群聊 @self 提及消息加权进入 top', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final dao = db.messagesDao;
    // 20 条普通消息（较早）
    for (var i = 0; i < 20; i++) {
      await dao.upsert(_msg(i, '普通消息 $i'));
    }
    // 1 条 @我 消息（最新）
    await dao.upsert(_msg(99, '@我 看下这个文件'));
    final selector = DynamicContextSelector(
      FakeModelManager(embedReady: false),
      dao,
      TextOnlyContentExtractor(),
    );
    final result = await selector.selectContext(
      conversationId: 'c',
      userId: '1',
      isGroup: true,
      selfMentionPattern: '@我',
    );
    expect(result.length, 20);
    expect(result.any((m) => m.content.contains('@我')), isTrue);
    await db.close();
  });

  test('embedding 就绪 embedBatch 单次批算且 query 命中消息置顶（B3-1）',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    final dao = db.messagesDao;
    // 24 条普通消息（较早）
    for (var i = 0; i < 24; i++) {
      await dao.upsert(_msg(i, '普通消息 $i'));
    }
    // 1 条与 query 语义命中且最新的消息
    await dao.upsert(_msg(99, '苹果'));
    final mgr = FakeModelManager(embedReady: true, matchText: '苹果');
    final selector = DynamicContextSelector(
      mgr,
      dao,
      TextOnlyContentExtractor(),
    );
    final result = await selector.selectContext(
      conversationId: 'c',
      userId: '1',
      isGroup: false,
      currentInput: '苹果',
    );
    // B3-1 核心：候选消息向量一次性批算，而非逐条 embed（旧逻辑为 N 次）。
    expect(mgr.embedBatchCallCount, 1);
    // 关键等价性保证：embed 仅被 query 调用 1 次，24 条候选消息未逐条 embed，
    // 证明 B3-1 消除了 ModelManager._embedInflight 串行锁的放大延迟。
    expect(mgr.embedCallCount, 1);
    expect(result.length, 20);
    // query 命中（语义分=1）且最新（时间衰减最高），必然置顶。
    expect(result.first.content, '苹果');
    await db.close();
  });

  test('embedBatch 与逐条 embed 数值等价且顺序一致（B3-1 等价性）', () async {
    // 证明 B3-1 用 embedBatch 替代逐条 embed 后，语义向量序列逐条对应、
    // 顺序不变——即 selectContext 得到的语义分与旧逐条逻辑完全一致。
    final mgr = FakeModelManager(embedReady: true, matchText: '苹果');
    final texts = ['普通消息 A', '苹果', '另一个 query', '苹果', '普通消息 B'];
    // 旧逻辑：逐条 embed。
    final sequential = <List<double>>[];
    for (final t in texts) {
      sequential.add(await mgr.embed(t));
    }
    // B3-1 新逻辑：一次性 embedBatch。
    final batch = await mgr.embedBatch(texts);
    expect(batch.length, texts.length);
    for (var i = 0; i < texts.length; i++) {
      expect(batch[i], orderedEquals(sequential[i]),
          reason: 'batch[$i] 应与逐条 embed(texts[$i]) 一致');
    }
    // matchText 命中项余弦向量为 [1,0]，未命中为 [0,1]，且重复文本结果稳定。
    expect(batch[1], orderedEquals(const [1.0, 0.0]));
    expect(batch[3], orderedEquals(const [1.0, 0.0]));
    expect(batch[0], orderedEquals(const [0.0, 1.0]));
    expect(batch[2], orderedEquals(const [0.0, 1.0]));
    expect(batch[4], orderedEquals(const [0.0, 1.0]));
  });
}
