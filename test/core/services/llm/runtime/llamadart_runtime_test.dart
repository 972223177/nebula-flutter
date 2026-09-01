import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart' show LlamaChatMessage;

import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show ChatMessage;
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';

/// 记录 dispose 是否被调用的可观测 manager（验证 releaseResources 委托）。
final class _SpyLocalLlmResourceManager implements LocalLlmResourceManager {
  bool disposed = false;

  @override
  Future<void> dispose() async => disposed = true;

  // 本地资源接口其余方法本地推理未用到，留空实现。
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 可配置 isChatLoaded + 记录 ensureChatLoaded 调用的 Fake manager
/// （验证 ensureReady 的 chatModel 就绪语义）。
final class _FakeChatResourceManager implements LocalLlmResourceManager {
  _FakeChatResourceManager({required this.chatLoaded});

  final bool chatLoaded;
  ModelInfo? lastEnsureChatModel;

  @override
  bool get isChatLoaded => chatLoaded;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    lastEnsureChatModel = model;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 不触发任何真实引擎的 Fake 通道。
final class _FakeChannel implements InferenceChannel {
  const _FakeChannel();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 可控通道：记录 streamChat 调用次数，返回可手动推进的流，并在订阅被取消时
/// 标记（验证串行抢占——gen2 启动前应 cancel gen1 的底层订阅）。
final class _ControlledChannel implements InferenceChannel {
  final List<StreamController<String>> controllers = [];
  final List<bool> cancelled = [];
  int callCount = 0;

  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    final index = callCount++;
    controllers.add(
      StreamController<String>(onCancel: () => cancelled[index] = true),
    );
    cancelled.add(false);
    return controllers[index].stream;
  }
}

const _msg = ChatMessage(role: 'user', content: 'hi');

const _testModel = ModelInfo(
  id: 'm1',
  name: 'm1',
  sizeBytes: 1024,
  quant: 'Q4_K_M',
  url: '',
  isEmbedding: false,
);

void main() {
  group('LlamadartRuntime.releaseResources（本地释放委托）', () {
    test('注入 resourceManager 时 releaseResources 应委托其 dispose', () async {
      final spy = _SpyLocalLlmResourceManager();
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: spy);
      await runtime.releaseResources();
      expect(spy.disposed, isTrue);
    });

    test('未注入 resourceManager 时 releaseResources 退化为 noop（不抛错）', () async {
      final runtime = LlamadartRuntime(const _FakeChannel());
      expect(() => runtime.releaseResources(), returnsNormally);
    });

    test('isLocal 为 true（本地端点元数据契约）', () {
      final runtime = LlamadartRuntime(const _FakeChannel());
      expect(runtime.isLocal, isTrue);
    });
  });

  group('LlamadartRuntime.ensureReady（chatModel 就绪语义）', () {
    test('chat 槽已就绪且未携带 chatModel 时应幂等短路（不抛、不重装载）', () async {
      // 修复「local 模式发消息不推理」B 兜底：调用方未携带 chatModel 但
      // chat 槽引擎已就绪 -> 信任现状短路；修复前此处必抛 StateError。
      final manager = _FakeChatResourceManager(chatLoaded: true);
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: manager);
      await runtime.ensureReady(); // chatModel: null
      expect(manager.lastEnsureChatModel, isNull); // 未触发重装载
    });

    test('chat 槽未就绪且未携带 chatModel 时仍抛 StateError（语义保持）', () async {
      final manager = _FakeChatResourceManager(chatLoaded: false);
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: manager);
      expect(
        () => runtime.ensureReady(),
        throwsA(isA<StateError>()),
      );
    });

    test('携带 chatModel 时应委托 ensureChatLoaded（即使 chat 槽已就绪，允许换模型）', () async {
      final manager = _FakeChatResourceManager(chatLoaded: true);
      final runtime = LlamadartRuntime(const _FakeChannel(), resourceManager: manager);
      await runtime.ensureReady(chatModel: _testModel);
      expect(manager.lastEnsureChatModel, same(_testModel));
    });
  });

  group('LlamadartRuntime.generate（CR-04 串行抢占）', () {
    test('连续两次 generate 串行启动：gen2 启动前抢占 cancel gen1（不撞 already in progress）',
        () async {
      final channel = _ControlledChannel();
      final runtime = LlamadartRuntime(channel);

      final gen1 = <String>[];
      final sub1 = runtime.generate(messages: const [_msg]).listen(gen1.add);
      await Future<void>.delayed(Duration.zero); // 串行链启动 gen1
      expect(channel.callCount, 1, reason: 'gen1 应先启动');
      expect(channel.cancelled[0], isFalse);

      // gen1 未结束时提交 gen2：gen2 排队，链执行时抢占 cancel gen1 再启动。
      final gen2 = <String>[];
      final sub2 = runtime.generate(messages: const [_msg]).listen(gen2.add);
      await Future<void>.delayed(Duration.zero); // 链执行：gen2 抢占 gen1 后启动
      expect(channel.cancelled[0], isTrue,
          reason: 'gen2 启动前应抢占取消 gen1 的底层订阅（native 释放）');
      expect(channel.callCount, 2, reason: 'gen2 应串行启动（第二次调用 channel）');

      // 数据正常产出（gen2 的流可用）。
      channel.controllers[1].add('你好');
      await Future<void>.delayed(Duration.zero);
      expect(gen2, ['你好']);

      await sub2.cancel();
      await sub1.cancel();
    });

    test('gen2 等待期间被 stopGeneration 关闭 controller → 不启动、不泄漏', () async {
      final channel = _ControlledChannel();
      final runtime = LlamadartRuntime(channel);

      final sub1 = runtime.generate(messages: const [_msg]).listen((_) {});
      await Future<void>.delayed(Duration.zero); // gen1 启动
      expect(channel.callCount, 1);

      final gen2 = <String>[];
      final sub2 = runtime.generate(messages: const [_msg]).listen(gen2.add);
      // 立即停止：等价用户 stopGeneration——关闭当前 controller（gen2 的）。
      runtime.cancel();
      await Future<void>.delayed(Duration.zero);
      // gen2 的流在启动前被关闭 → 不再发起原生调用（callCount 保持 1）。
      expect(channel.callCount, 1, reason: '等待期被 cancel 的 gen2 不应启动 native');
      expect(gen2, isEmpty);

      await sub2.cancel();
      await sub1.cancel();
    });
  });
}
