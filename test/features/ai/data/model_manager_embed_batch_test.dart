import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// 内存充足的 Fake 检测器，覆盖 [detectFacts] 返回可控事实，避免真实平台检测。
class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<CapabilityFacts> detectFacts() async => const CapabilityFacts(
        availableMemoryBytes: 8 * 1024 * 1024 * 1024,
        totalMemoryBytes: 16 * 1024 * 1024 * 1024,
        gpuBackend: GpuBackend.cpu,
        isGpuAvailable: true,
        platform: 'test',
      );

  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 返回已存在占位文件路径的 Fake 存储，仅用于通过 [ModelManager.load] 的文件存在门控。
class _FakeStorage extends ModelStorageRepository {
  _FakeStorage(this._path);
  final String _path;
  @override
  Future<String> finalPathFor(ModelInfo model) async => _path;
}

/// 聊天通道占位（B3-1 不触发推理），仅标记未就绪。
class _FakeChatChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

/// 确定性 embedding 通道：embed/embedBatch 均按文本 hash 返回定长向量，不加载真实模型；
/// 记录调用次数以验证批算委托行为（B3-1 性能保证的回归探针）。
class _DeterministicEmbedChannel extends LlmEngineChannel {
  int embedCount = 0;
  int embedBatchCount = 0;

  @override
  bool get isReady => true;

  @override
  Future<void> load(String modelPath, {int contextSize = 2048}) async {
    // 测试不加载真实模型，仅标记通道就绪供 ModelManager 通过门控。
  }

  @override
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    embedCount++;
    return _vecFor(text);
  }

  @override
  Future<List<List<double>>> embedBatch(List<String> texts,
      {bool normalize = true}) async {
    embedBatchCount++;
    return texts.map(_vecFor).toList();
  }

  List<double> _vecFor(String text) {
    final h = text.hashCode;
    return [(h % 100) / 100.0, ((h ~/ 100) % 100) / 100.0];
  }
}

void main() {
  test('ModelManager.embedBatch 与逐条 embed 数值等价且仅一次批算委托（B3-1 契约）',
      () async {
    // 准备一个已存在的占位文件，供 ModelManager.load 通过「文件存在」门控。
    final marker = File('${Directory.systemTemp.path}/mm_embed_marker.gguf');
    if (!await marker.exists()) await marker.create();

    final channel = _DeterministicEmbedChannel();
    final mgr = ModelManager(
      _FakeChatChannel(),
      channel,
      _FakeDetector(),
      _FakeStorage(marker.path),
    );

    const model = ModelInfo(
      id: 'test_embed',
      name: 'Test Embed',
      sizeBytes: 1024,
      quant: 'Q8_0',
      url: '',
      isEmbedding: true,
    );
    await mgr.load(model, slot: ModelSlot.embedding);
    expect(mgr.embeddingIsReady, isTrue);

    final texts = ['苹果', 'hello world', '项目进度同步', '苹果', 'foo bar'];
    // B3-1 新逻辑：一次性 embedBatch。
    final batch = await mgr.embedBatch(texts);

    // 旧逻辑对照：逐条 embed（顺序 await，串行锁排队但结果一致）。
    final sequential = <List<double>>[];
    for (final t in texts) {
      sequential.add(await mgr.embed(t));
    }

    // 数值等价：embedBatch[i] 与逐条 embed(texts[i]) 逐条对应、顺序不变。
    expect(batch.length, texts.length);
    for (var i = 0; i < texts.length; i++) {
      expect(batch[i], orderedEquals(sequential[i]),
          reason: 'embedBatch[$i] 应与逐条 embed(texts[$i]) 一致');
    }

    // B3-1 性能保证（回归保护）：embedBatch 一次性委托给通道，而非循环逐条 embed。
    // 若将来有人把 ModelManager.embedBatch 退化成循环调用 embed，下列断言将失败。
    expect(channel.embedBatchCount, 1);
    expect(channel.embedCount, sequential.length);
  });
}
