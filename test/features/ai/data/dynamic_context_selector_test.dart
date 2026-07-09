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
  FakeModelManager({this.embedReady = false, this.vec = const [1.0, 0.0]})
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  final bool embedReady;
  final List<double> vec;

  @override
  bool get embeddingIsReady => embedReady;

  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async => vec;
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
}
