import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime_factory.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/utils/providers.dart';

/// 可控 Fake [LlmEngineChannel]：直接复用 [InferenceChannel] 的回放流模式，
/// 不加载任何真实 GGUF 模型、不触碰原生推理后端。仅 [streamChat] 被覆写为
/// 回放伪造 chunk 流——这是验证「[llmRuntimeFactoryProvider] 注入的是真实通道
/// 而非内部 noop 占位」的关键区分点（noop 会在 streamChat 抛 UnsupportedError）。
class FakeLlmEngineChannel extends LlmEngineChannel {
  List<LlamaChatMessage>? lastHistory;
  String? lastGrammar;

  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    lastHistory = history;
    lastGrammar = grammar;
    final controller = StreamController<String>();
    for (final c in const ['hello', ' world']) {
      if (!controller.isClosed) controller.add(c);
    }
    Future.microtask(() {
      if (!controller.isClosed) controller.close();
    });
    return controller.stream;
  }
}

void main() {
  late ProviderContainer container;

  setUp(() async {
    // §3.1 接通后 llmRuntimeFactoryProvider 依赖配置存储（SharedPreferences /
    // SecureProviderStorage），测试容器需以内存版初始化，避免 PlatformException。
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        llmEngineChannelProvider.overrideWithValue(FakeLlmEngineChannel()),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        secureProviderStorageProvider.overrideWithValue(
          const SecureProviderStorage(),
        ),
      ],
    );
  });

  tearDown(() => container.dispose());

  test('llmRuntimeFactoryProvider 返回 LlmRuntimeFactory 实例', () async {
    final factory = await container.read(llmRuntimeFactoryProvider.future);
    expect(factory, isA<LlmRuntimeFactory>());
  });

  test(
    'llmRuntimeFactoryProvider.select(useCloud: false) 返回 LlamadartRuntime',
    () async {
      final factory = await container.read(llmRuntimeFactoryProvider.future);
      final local = factory.select(useCloud: false);
      // 验证注入的是真实的（Fake）LlamadartRuntime，而非无参构造出的 noop-channel 实例。
      expect(local, isA<LlamadartRuntime>());
    },
  );

  test(
    'llmRuntimeFactoryProvider 注入真实通道：generate 回放流且不抛 UnsupportedError',
    () async {
      final factory = await container.read(llmRuntimeFactoryProvider.future);
      final local = factory.select(useCloud: false);

      // noop 通道会在 streamChat 抛 UnsupportedError；真实通道（此处为 Fake）应回放流。
      // 若 provider 实际注入了 noop，本断言将捕获 UnsupportedError → 暴露 provider bug。
      final stream = local.generate(
        messages: const [ChatMessage(role: 'user', content: 'hi')],
      );
      final chunks = await stream.toList();

      expect(chunks, isNotEmpty);
      expect(chunks, ['hello', ' world']);
    },
  );

  test('llmRuntimeFactoryProvider.select(useCloud: true) 返回占位云端运行时', () async {
    final factory = await container.read(llmRuntimeFactoryProvider.future);
    final cloud = factory.select(useCloud: true);
    // 容器未配置任何云端 Provider：_buildCloudRuntime 注入 noProviderConfigured
    // （引导去 AI 服务配置），区别于「能力未落地」的 notImplemented 占位。
    final status = await cloud.checkStatus();
    expect(status.reason, LlmUnavailableReason.noProviderConfigured);
  });
}
