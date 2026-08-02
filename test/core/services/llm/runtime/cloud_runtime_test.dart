import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/runtime/cloud_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

void main() {
  group('CloudRuntime（_PlaceholderCloudRuntime）契约与 C1 双值断言', () {
    late LlmRuntime runtime;

    setUp(() => runtime = createPlaceholderCloudRuntime());

    test('占位 runtime 实现 LlmRuntime 接口', () {
      expect(runtime, isA<LlmRuntime>());
    });

    test('supportsPlanning 为 true（占位意图）且 isPlanningImplemented 为 false（能力事实）',
        () {
      // C1 双值断言：占位强模型意图支持规划，但真实规划能力未实现。
      expect(runtime.supportsPlanning, isTrue);
      expect(runtime.isPlanningImplemented, isFalse);
    });

    test('isLocal 为 false（云端端点）', () {
      expect(runtime.isLocal, isFalse);
    });

    test('checkStatus 返回 notImplemented（诚实声明占位不可用，F1）', () async {
      // 取代默认 available()，避免调用方门禁放行必然崩溃的 generate。
      final status = await runtime.checkStatus();
      expect(status.isAvailable, isFalse);
      expect(status.reason, equals(LlmUnavailableReason.notImplemented));
    });

    test('cancel 不抛异常（占位空实现安全）', () {
      expect(() => runtime.cancel(), returnsNormally);
    });

    test('ensureReady 不抛异常（占位 noop）', () {
      expect(() => runtime.ensureReady(), returnsNormally);
    });

    test('releaseResources 不抛异常（占位 noop）', () {
      expect(() => runtime.releaseResources(), returnsNormally);
    });

    test('generate 抛 UnsupportedError（骨架占位意图）', () {
      expect(
        () => runtime.generate(messages: const []),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
