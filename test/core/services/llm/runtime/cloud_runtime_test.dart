import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/runtime/cloud_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

void main() {
  group('CloudRuntime 契约与 C1 双值断言', () {
    late CloudRuntime runtime;

    setUp(() => runtime = CloudRuntime());

    test('CloudRuntime 实现 LlmRuntime 接口', () {
      expect(runtime, isA<LlmRuntime>());
    });

    test('supportsPlanning 为 true（占位意图）且 isPlanningImplemented 为 false（能力事实）',
        () {
      // C1 双值断言：占位强模型意图支持规划，但真实规划能力未实现。
      expect(runtime.supportsPlanning, isTrue);
      expect(runtime.isPlanningImplemented, isFalse);
    });

    test('cancel 不抛异常（占位空实现安全）', () {
      expect(() => runtime.cancel(), returnsNormally);
    });

    test('generate 抛 UnsupportedError（骨架占位意图）', () {
      expect(
        () => runtime.generate(messages: const []),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
