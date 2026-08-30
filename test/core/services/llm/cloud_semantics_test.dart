/// 决策 3：isCloudRuntimeOf 纯判定单测。
///
/// 验证「runtime 是否云端」语义：云端（isLocal=false）→true、本地（isLocal=true）
/// →false。`isCloudRuntime(Ref)` 的同步 `.value` 解析（未就绪→本地保守兜底，
/// 且**不挂起**——回归「重试卡 AiRestoring」）由 ProviderContainer 覆盖。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show activeLlmRuntimeProvider;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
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
}
