import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// 记录 embed/embedBatch 调用与事件顺序的 Fake 通道（不依赖原生引擎）。
class FakeEmbedChannel extends LlmEngineChannel {
  int loadCalls = 0;
  int disposeCalls = 0;
  int embedCalls = 0;
  int embedBatchCalls = 0;
  bool ready = false;

  /// 事件序列（startN / endN），用于验证 embedding 串行锁。
  final List<String> events = <String>[];
  int _counter = 0;

  @override
  Future<void> load(String modelPath, {int contextSize = 2048}) async {
    loadCalls++;
    ready = true;
  }

  @override
  bool get isReady => ready;

  @override
  Future<void> dispose() async {
    disposeCalls++;
    ready = false;
  }

  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    final idx = ++_counter;
    embedCalls++;
    events.add('start$idx');
    // 第一条更慢，放大若串行锁失效时的交错窗口。
    final delay = Duration(milliseconds: idx == 1 ? 30 : 5);
    await Future.delayed(delay);
    events.add('end$idx');
    return const [1.0, 2.0];
  }

  @override
  Future<List<List<double>>> embedBatch(List<String> texts,
      {bool normalize = true}) async {
    embedBatchCalls++;
    return texts.map((t) => const <double>[1.0]).toList();
  }
}

/// 注入可用内存的 Fake 检测器。
class _FakeDetector extends PlatformCapabilityDetector {
  CapabilityFacts facts = const CapabilityFacts(
    availableMemoryBytes: 8 * 1024 * 1024 * 1024,
    totalMemoryBytes: 16 * 1024 * 1024 * 1024,
    gpuBackend: GpuBackend.auto,
    isGpuAvailable: true,
    platform: 'macos',
  );

  @override
  Future<CapabilityFacts> detectFacts() async => facts;

  @override
  Future<int> getAvailableMemoryBytes() async => facts.availableMemoryBytes;
}

ModelInfo _model(String id, int sizeBytes, {bool isEmbedding = false}) =>
    ModelInfo(
      id: id,
      name: id,
      sizeBytes: sizeBytes,
      quant: 'Q8_0',
      url: 'https://example.com/$id.gguf',
      isEmbedding: isEmbedding,
    );

/// 在临时目录准备模型文件并构造 [ModelManager]，按 [slot] 加载 [model]。
Future<ModelManager> _managerWith(
  ModelSlot slot,
  ModelInfo model, {
  required FakeEmbedChannel chat,
  required FakeEmbedChannel embed,
}) async {
  final dir = await Directory.systemTemp.createTemp('mm_emb_');
  await File('${dir.path}/${model.id}.gguf').writeAsBytes([0]);
  final manager = ModelManager(
    chat,
    embed,
    _FakeDetector(),
    ModelStorageRepository(dir),
  );
  await manager.load(model, slot: slot);
  return manager;
}

void main() {
  group('ModelManager embedding 槽 委托与门控', () {
    test('embed 未加载 应 抛 ModelLoadException 且不调用通道', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final manager = ModelManager(
        chat,
        embed,
        _FakeDetector(),
        ModelStorageRepository(await Directory.systemTemp.createTemp('mm_1_')),
      );

      Object? caught;
      try {
        await manager.embed('你好');
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ModelLoadException>());
      expect(embed.embedCalls, 0);
    });

    test('embedBatch 未加载 应 抛 ModelLoadException', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final manager = ModelManager(
        chat,
        embed,
        _FakeDetector(),
        ModelStorageRepository(await Directory.systemTemp.createTemp('mm_2_')),
      );

      Object? caught;
      try {
        await manager.embedBatch(['a', 'b']);
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ModelLoadException>());
      expect(embed.embedBatchCalls, 0);
    });

    test('embed 已加载 应 委托 embedChannel 并返回向量', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final model = _model('emb', 24 * 1024 * 1024, isEmbedding: true);
      final manager = await _managerWith(
        ModelSlot.embedding,
        model,
        chat: chat,
        embed: embed,
      );

      final vec = await manager.embed('你好');

      expect(vec, const [1.0, 2.0]);
      expect(embed.embedCalls, 1);
      expect(manager.embeddingIsReady, isTrue);
    });

    test('embedBatch 已加载 应 委托 返回批向量', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final model = _model('emb', 24 * 1024 * 1024, isEmbedding: true);
      final manager = await _managerWith(
        ModelSlot.embedding,
        model,
        chat: chat,
        embed: embed,
      );

      final out = await manager.embedBatch(['a', 'b']);

      expect(out, hasLength(2));
      expect(out.every((v) => v.length == 1), isTrue);
      expect(embed.embedBatchCalls, 1);
    });

    test('embeddingIsReady 应 反映 embedChannel.isReady（加载前后翻转）',
        () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final model = _model('emb', 24 * 1024 * 1024, isEmbedding: true);
      final dir = await Directory.systemTemp.createTemp('mm_3_');
      await File('${dir.path}/${model.id}.gguf').writeAsBytes([0]);
      final manager = ModelManager(
        chat,
        embed,
        _FakeDetector(),
        ModelStorageRepository(dir),
      );

      expect(manager.embeddingIsReady, isFalse);
      await manager.load(model, slot: ModelSlot.embedding);
      expect(manager.embeddingIsReady, isTrue);
    });
  });

  group('ModelManager 双槽独立性（D-02）', () {
    test('仅加载 chat 应 不影响 embedding 状态与可用性', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final model = _model('m', 688 * 1024 * 1024);
      final manager = await _managerWith(
        ModelSlot.chat,
        model,
        chat: chat,
        embed: embed,
      );

      // chat 槽就绪，embedding 槽仍 Loading 且不可用。
      expect(manager.isReady, isTrue);
      expect(manager.embeddingIsReady, isFalse);
      expect(manager.embedStatus.value, isA<ModelLoadStatusLoading>());
      // embedding 通道完全未被触碰。
      expect(embed.loadCalls, 0);
      // 通过 embedding 槽推理仍须抛异常（未加载）。
      Object? caught;
      try {
        await manager.embed('x');
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<ModelLoadException>());
    });

    test('仅加载 embedding 应 不影响 chat 状态', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final model = _model('emb', 24 * 1024 * 1024, isEmbedding: true);
      final manager = await _managerWith(
        ModelSlot.embedding,
        model,
        chat: chat,
        embed: embed,
      );

      // embedding 槽就绪，chat 槽仍 Loading 且不可用。
      expect(manager.embeddingIsReady, isTrue);
      expect(manager.isReady, isFalse);
      expect(manager.status.value, isA<ModelLoadStatusLoading>());
      // chat 通道完全未被触碰。
      expect(chat.loadCalls, 0);
    });

    test('并发 embed 应 串行化（第二条等第一条完成才开始）', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final model = _model('emb', 24 * 1024 * 1024, isEmbedding: true);
      final manager = await _managerWith(
        ModelSlot.embedding,
        model,
        chat: chat,
        embed: embed,
      );

      final a = manager.embed('a');
      final b = manager.embed('b');
      await Future.wait([a, b]);

      // 事件顺序必须是 start1 → end1 → start2 → end2。
      expect(
        embed.events,
        <String>['start1', 'end1', 'start2', 'end2'],
      );
    });
  });

  group('ModelManager 加载门控 累加双槽体积（09-07 P3）', () {
    test('chat 已加载后 embedding 加载遇低内存 应 累加预检抛 ModelLoadException',
        () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final detector = _FakeDetector(); // 默认 8GB，chat 加载可过
      final dir = await Directory.systemTemp.createTemp('mm_acc_');
      await File('${dir.path}/minicpm5.gguf').writeAsBytes([0]);
      final manager = ModelManager(
        chat,
        embed,
        detector,
        ModelStorageRepository(dir),
      );

      // chat 槽加载成功（8GB 充足），记下其体积供累加预检。
      await manager.load(
        _model('minicpm5', 688 * 1024 * 1024),
        slot: ModelSlot.chat,
      );
      expect(manager.isReady, isTrue);

      // 模拟内存骤降至 100MB，再加载 embedding：应累加 chat(688MB)+embed(24MB)
      // 判定不足并拒绝，且绝不触碰 embed 通道 load。
      detector.facts = const CapabilityFacts(
        availableMemoryBytes: 100 * 1024 * 1024,
        totalMemoryBytes: 16 * 1024 * 1024 * 1024,
        gpuBackend: GpuBackend.auto,
        isGpuAvailable: true,
        platform: 'macos',
      );
      Object? caught;
      try {
        await manager.load(
          _model('minilm_embed', 24 * 1024 * 1024, isEmbedding: true),
          slot: ModelSlot.embedding,
        );
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<ModelLoadException>());
      expect(caught.toString(), contains('MB'));
      expect(embed.loadCalls, 0, reason: '低内存下不应调用 embed 通道 load');
    });

    test('双槽均加载且内存充足 应 不抛', () async {
      final chat = FakeEmbedChannel();
      final embed = FakeEmbedChannel();
      final detector = _FakeDetector(); // 默认 8GB
      final dir = await Directory.systemTemp.createTemp('mm_acc2_');
      await File('${dir.path}/minicpm5.gguf').writeAsBytes([0]);
      await File('${dir.path}/minilm_embed.gguf').writeAsBytes([0]);
      final manager = ModelManager(
        chat,
        embed,
        detector,
        ModelStorageRepository(dir),
      );

      await manager.load(
        _model('minicpm5', 688 * 1024 * 1024),
        slot: ModelSlot.chat,
      );
      await manager.load(
        _model('minilm_embed', 24 * 1024 * 1024, isEmbedding: true),
        slot: ModelSlot.embedding,
      );
      expect(manager.isReady, isTrue);
      expect(manager.embeddingIsReady, isTrue);
    });
  });
}
