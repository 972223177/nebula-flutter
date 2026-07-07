import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';

/// 1GB 字节常量（与实现阈值换算保持一致）。
const int _oneGb = 1024 * 1024 * 1024;

/// 构造测试用 [CapabilityFacts]。
///
/// [gpuBackend] 默认 [GpuBackend.auto]（裁决仅看 [isGpuAvailable] 与内存字段）。
CapabilityFacts _facts({
  required int availableMemoryBytes,
  required int totalMemoryBytes,
  required bool isGpuAvailable,
  GpuBackend gpuBackend = GpuBackend.auto,
  String platform = 'android',
}) =>
    CapabilityFacts(
      availableMemoryBytes: availableMemoryBytes,
      totalMemoryBytes: totalMemoryBytes,
      gpuBackend: gpuBackend,
      isGpuAvailable: isGpuAvailable,
      platform: platform,
    );

void main() {
  group('evaluateCapability 诚实裁决', () {
    test('RAM=3.9GB 且 GPU 可用 应 返回 Unsupported（内存不足）', () {
      final facts = _facts(
        availableMemoryBytes: (3.9 * _oneGb).round(),
        totalMemoryBytes: 8 * _oneGb,
        isGpuAvailable: true,
        platform: 'android',
      );

      final result = evaluateCapability(facts);

      expect(result, isA<LlmUnsupported>());
      final unsupported = result as LlmUnsupported;
      expect(unsupported.reason, contains('内存不足'));
    });

    test('RAM=8GB 且 GPU 不可用 应 返回 Unsupported（Metal GPU 或 Android Vulkan）', () {
      final facts = _facts(
        availableMemoryBytes: 8 * _oneGb,
        totalMemoryBytes: 8 * _oneGb,
        isGpuAvailable: false,
        platform: 'ios',
      );

      final result = evaluateCapability(facts);

      expect(result, isA<LlmUnsupported>());
      final unsupported = result as LlmUnsupported;
      expect(unsupported.reason, contains('Metal GPU 或 Android Vulkan'));
    });

    test('RAM=8GB 且 GPU 可用 应 返回 Supported', () {
      final facts = _facts(
        availableMemoryBytes: 8 * _oneGb,
        totalMemoryBytes: 8 * _oneGb,
        isGpuAvailable: true,
        gpuBackend: GpuBackend.metal,
        platform: 'ios',
      );

      final result = evaluateCapability(facts);

      expect(result, isA<LlmSupported>());
      final supported = result as LlmSupported;
      // 8GB -> 8192 MB
      expect(supported.totalRamMB, equals(8192));
      expect(supported.gpuType, equals(GpuBackend.metal));
    });

    test('RAM 恰好 4GB 且 GPU 可用 应 返回 Supported（边界值）', () {
      final facts = _facts(
        availableMemoryBytes: _oneGb * 4,
        totalMemoryBytes: _oneGb * 4,
        isGpuAvailable: true,
        gpuBackend: GpuBackend.vulkan,
        platform: 'android',
      );

      final result = evaluateCapability(facts);

      expect(result, isA<LlmSupported>());
    });
  });
}
