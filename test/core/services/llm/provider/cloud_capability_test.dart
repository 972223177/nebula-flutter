import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/anthropic_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_endpoint_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_runtime.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart';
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
        const CustomEndpointProvider(
          null,
          'custom',
          true,
        ).supportsStructuredOutput,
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
        CustomRuntime(
          config,
          supportsStructuredOutput: true,
        ).supportsStructuredOutput,
        isTrue,
      );
    });
  });

  group('CustomEndpointProvider→CustomRuntime 能力透传', () {
    test('provider 的 supportsStructuredOutput 应传入 runtime', () {
      // createRuntime 现校验 HTTPS，用合法 https 端点。
      const secureConfig = ProviderConfig(
        providerId: 'custom',
        endpoint: 'https://api.example.com/v1',
        modelName: 'm',
      );
      final runtime =
          const CustomEndpointProvider(
                null,
                'custom',
                true,
              ).createRuntime(secureConfig)
              as CustomRuntime;
      expect(runtime.supportsStructuredOutput, isTrue);
    });
  });

  group('validateEndpointScheme (AR-1 非 HTTPS 阻止)', () {
    test('https 应合法', () {
      expect(validateEndpointScheme('https://api.openai.com/v1'), isNull);
    });

    test('http 非回环应阻止', () {
      expect(validateEndpointScheme('http://api.example.com/v1'), isNotNull);
    });

    test('http 回环（本地调试）应放行', () {
      expect(validateEndpointScheme('http://localhost:8080/v1'), isNull);
      expect(validateEndpointScheme('http://127.0.0.1:11434/v1'), isNull);
    });

    test('无法解析的 URL 应报错', () {
      expect(validateEndpointScheme('not a url'), isNotNull);
    });
  });
}
