/// 决策 3：isCloudRuntimeOf 纯判定单测。
///
/// 验证「runtime 是否云端」语义：云端（isLocal=false）→true、本地（isLocal=true）
/// →false。`isCloudRuntime(Ref)` 的同步 `.value` 解析（未就绪→本地保守兜底，
/// 且**不挂起**——回归「重试卡 AiRestoring」）由 ProviderContainer 覆盖。
///
/// v14：`resolveActiveRuntime`（SmartReply 等「必须拿到具体 runtime」场景的有界
/// 解析）——已就绪返回原 runtime；永不 resolve 时有界超时回落本地，不永久挂起
/// （回归「SmartReply 卡模型加载中无输出」）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show
        activeLlmRuntimeProvider,
        llmEngineChannelProvider,
        localLlmResourceManagerProvider;
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 可控 isLocal 的 Fake runtime（模拟本地/云端推理来源）。
class _FakeRuntime extends LlmRuntime {
  final bool local;
  const _FakeRuntime({this.local = false});
  @override
  bool get isLocal => local;
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream.empty();
  @override
  void cancel() {}
}

/// 回落实例 [LlamadartRuntime] 的通道依赖（不触碰原生推理后端）。
class _FakeChannel extends LlmEngineChannel {
  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) =>
      const Stream.empty();
}

/// 回落实例 [LlamadartRuntime] 的 resourceManager 依赖（纯 Dart，无副作用）。
class _FakeController implements LlmModelController {
  @override
  Future<void> load(ModelInfo model,
          {required ModelSlot slot, int contextSize = 2048}) async {}

  @override
  void unload() {}

  @override
  void unloadSlot(ModelSlot slot) {}

  @override
  bool get isReady => false;
}

void main() {
  test('云端 runtime（isLocal=false）isCloudRuntimeOf 返回 true', () {
    expect(isCloudRuntimeOf(const _FakeRuntime(local: false)), isTrue);
  });

  test('本地 runtime（isLocal=true）isCloudRuntimeOf 返回 false', () {
    expect(isCloudRuntimeOf(const _FakeRuntime(local: true)), isFalse);
  });

  group('isCloudRuntime 同步 .value 解析（防挂起回归）', () {
    test('runtime 未就绪（永不 resolve）时 .value 为 null（isCloudRuntime 判本地）',
        () {
      // 回归「重试卡 AiRestoring」：isCloudRuntime 现读 activeLlmRuntimeProvider
      // 的同步 .value 而非 await .future——future 永不 resolve 时 .value == null，
      // isCloudRuntime 立即返回 false（视为本地，保守不跳过装载），不挂起。
      final container = ProviderContainer(overrides: [
        activeLlmRuntimeProvider.overrideWith(
          (ref) => Completer<LlmRuntime>().future, // 永不 resolve
        ),
      ]);
      addTearDown(container.dispose);

      // 同步读取即得 null，无需等待 future（若实现回退 await .future 则此断言
      // 前会永久挂起，测试直接卡死暴露回归）。
      expect(container.read(activeLlmRuntimeProvider).value, isNull);
    });

    test('runtime 已就绪 应 按 isLocal 判定', () async {
      final container = ProviderContainer(overrides: [
        activeLlmRuntimeProvider.overrideWith(
          (ref) async => const _FakeRuntime(local: false),
        ),
      ]);
      addTearDown(container.dispose);

      // 等就绪后 .value 非 null，isCloudRuntimeOf(runtime) 判定云端。
      final asyncValue = container.read(activeLlmRuntimeProvider);
      await Future<void>.delayed(Duration.zero);
      final runtime = container.read(activeLlmRuntimeProvider).value;
      expect(runtime, isNotNull);
      expect(isCloudRuntimeOf(runtime!), isTrue);
      expect(asyncValue.isLoading, isTrue); // 首读时尚未 resolve（异步）
    });
  });

  group('resolveActiveRuntime 有界解析（防挂起回归，v14）', () {
    test('runtime 已就绪 应 原样返回激活 runtime（不回落本地）', () async {
      // ProviderContainer 非 Ref，经 probe provider 拿 Ref 调用 helper。
      final probe = FutureProvider<LlmRuntime>(
        (ref) => resolveActiveRuntime(ref,
            timeout: const Duration(milliseconds: 100)),
      );
      final container = ProviderContainer(overrides: [
        activeLlmRuntimeProvider.overrideWith(
          (ref) async => const _FakeRuntime(local: false),
        ),
      ]);
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);

      final resolved = await container.read(probe.future);
      expect(resolved.isLocal, isFalse);
      expect(identical(resolved, const _FakeRuntime(local: false)), isTrue,
          reason: '已就绪应直接返回激活 runtime，不构造本地回落实例');
    });

    test('runtime 永不 resolve 应 有界超时回落本地（不永久挂起）', () async {
      // 回归「SmartReply 卡模型加载中无输出」：旧实现裸 await
      // activeLlmRuntimeProvider.future，该 future 永不 resolve 时调用方
      // 永久挂起。现经 resolveActiveRuntime 有界等待 + 本地回落。
      final probe = FutureProvider<LlmRuntime>(
        (ref) => resolveActiveRuntime(ref,
            timeout: const Duration(milliseconds: 100)),
      );
      final container = ProviderContainer(overrides: [
        activeLlmRuntimeProvider.overrideWith(
          (ref) => Completer<LlmRuntime>().future, // 永不 resolve
        ),
        // 回落实例的依赖：轻量 fake，避免 OomMonitor 轮询平台通道/原生初始化。
        llmEngineChannelProvider.overrideWithValue(_FakeChannel()),
        localLlmResourceManagerProvider.overrideWithValue(
          LocalLlmResourceManager(_FakeController()),
        ),
      ]);
      addTearDown(container.dispose);

      final sw = Stopwatch()..start();
      final runtime = await container.read(probe.future);
      sw.stop();

      expect(runtime.isLocal, isTrue, reason: '未就绪应回落本地 runtime（保守）');
      expect(sw.elapsedMilliseconds, lessThan(3000),
          reason: '有界等待不得永久挂起（若裸 await 永不 resolve，本测试将卡死）');
    });
  });
}
