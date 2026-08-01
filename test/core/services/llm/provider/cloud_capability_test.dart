import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_endpoint_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_runtime.dart';

/// CLOUD-08 capability gate 能力位测试（Phase 8）：
/// 各 Provider / Runtime 的 `supportsStructuredOutput` 取值符合预期。
void main() {
  const config = ProviderConfig(
    providerId: 'x',
    endpoint: 'http://x/v1',
    modelName: 'm',
  );

  group('CloudProvider.supportsStructuredOutput', () {
    test('OpenAI/Anthropic 原生应 true', () {
      expect(const OpenAiProvider().supportsStructuredOutput, isTrue);
      expect(const AnthropicProvider().supportsStructuredOutput, isTrue);
    });

    test('Custom 默认应 false（弱模型可能忽略 response_format）', () {
      expect(const CustomEndpointProvider().supportsStructuredOutput, isFalse);
    });

    test('Custom 可显式置 true', () {
      expect(
        const CustomEndpointProvider(null, 'custom', true).supportsStructuredOutput,
        isTrue,
      );
    });
  });

  group('LlmRuntime.supportsStructuredOutput', () {
    test('OpenAiRuntime/AnthropicRuntime 应 true', () {
      expect(OpenAiRuntime(config).supportsStructuredOutput, isTrue);
      expect(AnthropicRuntime(config).supportsStructuredOutput, isTrue);
    });

    test('CustomRuntime 默认应 false', () {
      expect(CustomRuntime(config).supportsStructuredOutput, isFalse);
    });

    test('CustomRuntime 可注入 true', () {
      expect(
        CustomRuntime(config, supportsStructuredOutput: true).supportsStructuredOutput,
        isTrue,
      );
    });
  });

  group('CustomEndpointProvider→CustomRuntime 能力透传', () {
    test('provider 的 supportsStructuredOutput 应传入 runtime', () {
      final runtime = const CustomEndpointProvider(null, 'custom', true)
          .createRuntime(config) as CustomRuntime;
      expect(runtime.supportsStructuredOutput, isTrue);
    });
  });
}
