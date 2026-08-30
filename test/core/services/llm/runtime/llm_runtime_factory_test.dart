import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime_factory.dart';

void main() {
  group('LlmRuntimeFactory.select / resolve 选择', () {
    late LlmRuntimeFactory factory;

    setUp(() => factory = LlmRuntimeFactory());

    test('select(useCloud: false) 返回 LlamadartRuntime 实例', () {
      final rt = factory.select(useCloud: false);
      expect(rt, isA<LlamadartRuntime>());
    });

    test('select(useCloud: true) 返回占位云端实例', () async {
      final rt = factory.select(useCloud: true);
      // 占位类为私有 (_PlaceholderCloudRuntime)，以 checkStatus=notImplemented 区分。
      expect(rt, isA<LlmRuntime>());
      expect(await rt.checkStatus(),
          isA<LlmEndpointStatus>().having((s) => s.reason, 'reason', LlmUnavailableReason.notImplemented));
    });

    test('resolve(local) 返回 LlamadartRuntime', () {
      expect(factory.resolve(RuntimePreference.local), isA<LlamadartRuntime>());
    });

    test('resolve(cloud) 返回占位云端实例', () async {
      final rt = factory.resolve(RuntimePreference.cloud);
      expect(await rt.checkStatus(),
          isA<LlmEndpointStatus>().having((s) => s.reason, 'reason', LlmUnavailableReason.notImplemented));
    });
  });

  group('CloudRuntime.generate 骨架占位意图', () {
    test('CloudRuntime.generate() 抛 UnsupportedError', () {
      final factory = LlmRuntimeFactory();
      final cloud = factory.cloud;
      expect(
        () => cloud.generate(messages: const []),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
