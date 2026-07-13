import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// 记录调用与事件顺序的 Fake 推理通道（不依赖原生引擎，仅记录）。
class FakeLlmEngineChannel extends LlmEngineChannel {
  int loadCalls = 0;
  int disposeCalls = 0;
  bool ready = false;

  /// 事件序列（startN / emitN），用于验证单推理队列串行化。
  final List<String> events = <String>[];
  int _streamCounter = 0;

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
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    final idx = ++_streamCounter;
    events.add('start$idx');
    final controller = StreamController<String>();
    // 第一条流故意更慢，放大若队列失效时的交错窗口。
    final delay = Duration(milliseconds: idx == 1 ? 40 : 10);
    final timer = Timer(delay, () {
      events.add('emit$idx');
      controller.add('chunk$idx');
      controller.close();
    });
    controller.onCancel = () {
      timer.cancel();
    };
    return controller.stream;
  }
}

/// 加载后声称引擎真实选中 [GpuBackend.metal] 的 Fake 通道，
/// 用于验证 [ModelManager] 加载后回写「真实后端」而非能力预测值。
class _FakeChannelMetalBackend extends FakeLlmEngineChannel {
  @override
  GpuBackend? get loadedBackend => GpuBackend.metal;
}

/// 记录底层 streamChat 调用与订阅存活状态的 Fake 通道（用于取消竞态验证）。
///
/// [streamChat] 返回永不 emit/close 的 [Stream]（模拟原生死锁挂起），
/// 借 [created] / [streamChatCalls] 验证「串行锁等待期间被取消」不会启动
/// 孤立原生推理（Bug #generateStream-cancel-timeout）。
class _HangSpyChannel extends LlmEngineChannel {
  int streamChatCalls = 0;
  final List<StreamController<String>> created = <StreamController<String>>[];

  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    streamChatCalls++;
    final controller = StreamController<String>();
    created.add(controller);
    return controller.stream; // 永不 emit/close，模拟挂起
  }
}

/// 加载时故意延迟的 Fake 通道（模拟真实模型加载耗时，验证 [whenChatReady] 复用在途）。
class _SlowLoadChannel extends FakeLlmEngineChannel {
  _SlowLoadChannel(this.delay);
  final Duration delay;
  @override
  Future<void> load(String modelPath, {int contextSize = 2048}) async {
    loadCalls++;
    await Future.delayed(delay);
    ready = true;
  }
}

/// 加载必失败的 Fake 通道（验证 [whenChatReady] 在途失败不向外抛错）。
class _FailLoadChannel extends FakeLlmEngineChannel {
  @override
  Future<void> load(String modelPath, {int contextSize = 2048}) async {
    loadCalls++;
    throw Exception('boom');
  }
}

/// 注入可用内存的 Fake 检测器。
class FakeDetector extends PlatformCapabilityDetector {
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

ModelInfo _model(String id, int sizeBytes) => ModelInfo(
      id: id,
      name: id,
      sizeBytes: sizeBytes,
      quant: 'Q4_K_M',
      url: 'https://example.com/$id.gguf',
    );

void main() {
  group('ModelManager load 内存门控', () {
    test('内存不足 应 拒绝调用 channel.load 并抛 ModelLoadException', () async {
      final dir = await Directory.systemTemp.createTemp('mm_gate_');
      final model = _model('m', 688 * 1024 * 1024);
      // 文件存在，确保走到 canLoadModel 检查而非文件缺失检查。
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = FakeLlmEngineChannel();
      final detector = FakeDetector()
        ..facts = const CapabilityFacts(
          availableMemoryBytes: 1 * 1024 * 1024 * 1024, // 1GB < 所需 ~1.05GB
          totalMemoryBytes: 16 * 1024 * 1024 * 1024,
          gpuBackend: GpuBackend.auto,
          isGpuAvailable: true,
          platform: 'macos',
        );
      final manager =
          ModelManager(channel, FakeLlmEngineChannel(), detector, ModelStorageRepository(dir));

      Object? caught;
      try {
        await manager.load(model, slot: ModelSlot.chat);
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ModelLoadException>());
      expect(channel.loadCalls, 0);
      expect(manager.status.value, isA<ModelLoadStatusError>());
    });

    test('内存充足 应 调用 channel.load 且状态转 ready', () async {
      final dir = await Directory.systemTemp.createTemp('mm_ok_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(model, slot: ModelSlot.chat);

      expect(channel.loadCalls, 1);
      expect(manager.status.value, isA<ModelLoadStatusReady>());
    });

    test('加载成功 应 回写 引擎真实后端（真实优先于预测值）', () async {
      final dir = await Directory.systemTemp.createTemp('mm_backend_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = _FakeChannelMetalBackend();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(model, slot: ModelSlot.chat);

      // 引擎声称实际选中 Metal → 应回写为 metal，而非能力预测值 auto。
      expect(manager.loadedBackend, GpuBackend.metal);
    });

    test('通道未暴露后端 应 回退 到能力预测值', () async {
      final dir = await Directory.systemTemp.createTemp('mm_backend_fb_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      // FakeLlmEngineChannel 不实现 loadedBackend（真实通道才有）→ 应回退预测值。
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(model, slot: ModelSlot.chat);

      // FakeDetector 的 gpuBackend 默认 auto → 回退为 auto。
      expect(manager.loadedBackend, GpuBackend.auto);
    });
  });

  group('ModelManager 引用计数', () {
    test('同模型重复 load 应 仅 load 一次', () async {
      final dir = await Directory.systemTemp.createTemp('mm_ref_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(model, slot: ModelSlot.chat);
      await manager.load(model, slot: ModelSlot.chat);

      expect(channel.loadCalls, 1);
    });

    test('unload 引用计数归零 应 调用 channel.dispose 一次', () async {
      final dir = await Directory.systemTemp.createTemp('mm_unload_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(model, slot: ModelSlot.chat);
      await manager.load(model, slot: ModelSlot.chat);
      manager.unload();
      manager.unload();

      expect(channel.disposeCalls, 1);
    });

    test('forceUnload 应 强制归零并 dispose', () async {
      final dir = await Directory.systemTemp.createTemp('mm_force_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(model, slot: ModelSlot.chat);
      await manager.forceUnload();

      expect(channel.disposeCalls, 1);
      expect(manager.isReady, isFalse);
      expect(manager.status.value, isA<ModelLoadStatusLoading>());
    });

    test(
        'forceUnload 在 unloadChat 之后 应 仅 dispose 仍存活的 embedding 槽'
        '（不重复 dispose 已释放的 chat 通道）', () async {
      final dir = await Directory.systemTemp.createTemp('mm_force_partial_');
      final chatModel = _model('m', 688 * 1024 * 1024);
      final embedModel = const ModelInfo(
        id: 'e',
        name: 'e',
        sizeBytes: 24 * 1024 * 1024,
        quant: 'Q8_0',
        url: 'https://example.com/e.gguf',
        isEmbedding: true,
      );
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      await File('${dir.path}/e.gguf').writeAsBytes([0]);
      final chatChannel = FakeLlmEngineChannel();
      final embedChannel = FakeLlmEngineChannel();
      final manager = ModelManager(
        chatChannel,
        embedChannel,
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      await manager.load(chatModel, slot: ModelSlot.chat);
      await manager.load(embedModel, slot: ModelSlot.embedding);
      // 切换默认模型：仅卸 chat 槽（保留 embedding 常驻），chat 通道已 dispose 一次。
      await manager.unloadChat();
      expect(chatChannel.disposeCalls, 1);

      // 进程退出清理：forceUnload 不得对已释放的 chat 通道再次 dispose，
      // 否则会挂在 LlamaEngine.dispose 的 rp.first 导致退出握手永不回复、进程悬挂。
      await manager.forceUnload();

      expect(chatChannel.disposeCalls, 1,
          reason: 'chat 槽已提前释放，forceUnload 不应重复 dispose');
      expect(embedChannel.disposeCalls, 1,
          reason: 'embedding 槽仍存活，forceUnload 应释放一次');
      expect(ModelManager.didLoadModel, isFalse);
    });
  });

  group('ModelManager generateStream 单推理队列', () {
    test('并发推理 应 串行化（第二条在第一个流消费完后才开始）', () async {
      final dir = await Directory.systemTemp.createTemp('mm_queue_');
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );
      final history = [
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: 'hi'),
      ];

      final a = manager.generateStream(history).toList();
      final b = manager.generateStream(history).toList();
      final results = await Future.wait([a, b]);

      // 事件顺序必须是 start1 → emit1 → start2 → emit2（第二条等第一条流结束）。
      expect(channel.events.indexOf('start2'),
          greaterThan(channel.events.indexOf('emit1')));
      expect(results[0], <String>['chunk1']);
      expect(results[1], <String>['chunk2']);
    });
  });

  group('ModelManager generateStream 取消竞态', () {
    test('串行锁等待期间被取消 应 不启动孤立原生推理（避免未捕获超时）', () async {
      final dir = await Directory.systemTemp.createTemp('mm_cancel_');
      final channel = _HangSpyChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );

      // 订阅两条流（模拟 SmartReplyService.generate → Notifier._sub），
      // 避免无监听者时 addError 成为未捕获异常。
      final sub1 = manager.generateStream([]).listen((_) {});
      await Future.delayed(Duration.zero);
      // 第二条进入时串行锁被第一条占用，_startStreamChat 挂起在 await。
      final sub2 = manager.generateStream([]).listen((_) {});
      await Future.delayed(Duration.zero);

      // 模拟面板关闭：Notifier.cancel → SmartReplyService.cancel → cancelChat。
      manager.cancelChat();
      await Future.delayed(const Duration(milliseconds: 50));

      // 只有第一条真正启动了底层原生推理；第二条在等待期间被取消，
      // 不应再启动新的原生推理（否则其 30s 超时会在无人订阅时成为未捕获异常）。
      expect(channel.streamChatCalls, 1);
      // 所有创建的底层流都已无活跃订阅（原生推理已停止）。
      expect(channel.created.every((c) => !c.hasListener), isTrue);
      sub1.cancel();
      sub2.cancel();
    });
  });

  group('ModelManager whenChatReady 复用在途加载', () {
    test('空闲未加载 应 立即返回（不阻塞，交由调用方自行 load）', () async {
      final dir = await Directory.systemTemp.createTemp('mm_when_idle_');
      final manager = ModelManager(
        FakeLlmEngineChannel(),
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );
      // 默认未加载、无在途加载 → whenChatReady 立即返回，不再 30s 轮询。
      await manager.whenChatReady();
      expect(manager.isReady, isFalse);
    });

    test('在途加载进行中 应 复用并随加载成功完成', () async {
      final dir = await Directory.systemTemp.createTemp('mm_when_inflight_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = _SlowLoadChannel(const Duration(milliseconds: 50));
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );
      // 模拟其他模块先触发加载（不 await），本模块随后等待其完成。
      final loadFuture = manager.load(model, slot: ModelSlot.chat);
      await manager.whenChatReady();
      await loadFuture;

      expect(manager.isReady, isTrue,
          reason: 'whenChatReady 应复用先到者的加载而非自行轮询');
    });

    test('在途加载失败 应 不向外抛错且由调用方重新判定 isReady', () async {
      final dir = await Directory.systemTemp.createTemp('mm_when_fail_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = _FailLoadChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );
      final loadFuture =
          manager.load(model, slot: ModelSlot.chat).catchError((_) {});
      // whenChatReady 不应把在途失败抛给等待方（交由调用方重新判定 isReady）。
      await manager.whenChatReady();
      await loadFuture;

      expect(manager.isReady, isFalse);
      expect(manager.status.value, isA<ModelLoadStatusError>());
    });

    test('已就绪 应 立即返回', () async {
      final dir = await Directory.systemTemp.createTemp('mm_when_ready_');
      final model = _model('m', 688 * 1024 * 1024);
      await File('${dir.path}/m.gguf').writeAsBytes([0]);
      final channel = FakeLlmEngineChannel();
      final manager = ModelManager(
        channel,
        FakeLlmEngineChannel(),
        FakeDetector(),
        ModelStorageRepository(dir),
      );
      await manager.load(model, slot: ModelSlot.chat);

      await manager.whenChatReady();

      expect(manager.isReady, isTrue);
    });
  });
}
