import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/platform_capability/mobile/platform_capability_android.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';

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

/// 可控返回可用内存的 Fake 检测器（不触碰真实平台实现，供 OomMonitor 测试）。
class _FakeMemoryDetector extends PlatformCapabilityDetector {
  _FakeMemoryDetector(this.available);
  final int available;

  @override
  Future<int> getAvailableMemoryBytes() async => available;

  @override
  Future<CapabilityFacts> detectFacts() async => _facts(
        availableMemoryBytes: available,
        totalMemoryBytes: 16 * _oneGb,
        isGpuAvailable: true,
      );
}

/// 构造测试用 [ModelInfo]。
ModelInfo _model(String id, int sizeBytes) => ModelInfo(
      id: id,
      name: id,
      sizeBytes: sizeBytes,
      quant: 'Q8_0',
      url: 'https://example.com/$id.gguf',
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

    test('RAM=8GB 且无 GPU 加速(CPU 后端兜底) 应 返回 Supported(cpu)', () {
      final facts = _facts(
        availableMemoryBytes: 8 * _oneGb,
        totalMemoryBytes: 8 * _oneGb,
        isGpuAvailable: false,
        gpuBackend: GpuBackend.cpu,
        platform: 'android',
      );

      final result = evaluateCapability(facts);

      expect(result, isA<LlmSupported>());
      final supported = result as LlmSupported;
      expect(supported.gpuType, equals(GpuBackend.cpu));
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

  // ── 09-07 getAvailableMemoryBytes / OomMonitor ──────────────────────────────

  group('getAvailableMemoryBytes 缓存（避免 2s 轮询重复检测日志）', () {
    setUpAll(() => TestWidgetsFlutterBinding.ensureInitialized());

    const channel = MethodChannel('com.nebula.flutter/platform_capability');

    /// 注册 mock：统计 [getCapabilityFacts]（即原生全量检测）被调用次数。
    void installMock(int Function() count) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getCapabilityFacts') {
          count();
          return {
            'availableMemoryBytes': 8 * _oneGb,
            'totalMemoryBytes': 8 * _oneGb,
            'gpuBackend': 'vulkan',
            'isGpuAvailable': true,
            'platform': 'android',
          };
        }
        return null;
      });
    }

    void uninstallMock() =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);

    test('Android impl 多次调用 getAvailableMemoryBytes 应 仅触发一次原生检测',
        () async {
      var detectCount = 0;
      installMock(() => detectCount++);
      try {
        final impl = AndroidPlatformCapability();
        await impl.getAvailableMemoryBytes();
        await impl.getAvailableMemoryBytes();
        await impl.getAvailableMemoryBytes();
        expect(detectCount, equals(1));
      } finally {
        uninstallMock();
      }
    });

    test('Detector 多次轮询 getAvailableMemoryBytes 应 仅触发一次原生检测',
        () async {
      var detectCount = 0;
      installMock(() => detectCount++);
      try {
        final detector = PlatformCapabilityDetector();
        await detector.getAvailableMemoryBytes();
        await detector.getAvailableMemoryBytes();
        await detector.getAvailableMemoryBytes();
        expect(detectCount, equals(1));
      } finally {
        uninstallMock();
      }
    }, skip: !Platform.isAndroid);
  });

  test('Detector.getAvailableMemoryBytes 在桌面端 应 返回非负且页对齐（成功）或 0（保守兜底）',
      () async {
    final detector = PlatformCapabilityDetector();
    final bytes = await detector.getAvailableMemoryBytes();
    expect(bytes, isA<int>());
    expect(bytes, greaterThanOrEqualTo(0));
    // 成功时应为页大小(4096)整数倍；失败按契约返回 0（err toward unavailable）。
    expect(bytes == 0 || bytes % 4096 == 0, isTrue);
  }, skip: !Platform.isMacOS && !Platform.isLinux);

  group('OomMonitor 三态判定与加载预检', () {
    test('2s 轮询 应 按可用内存三态判定', () async {
      final critical = OomMonitor(_FakeMemoryDetector(50 * 1024 * 1024));
      final warning = OomMonitor(_FakeMemoryDetector(120 * 1024 * 1024));
      final safe = OomMonitor(_FakeMemoryDetector(8 * 1024 * 1024 * 1024));
      // 首轮轮询在构造后 2s 触发，等待一次周期。
      await Future.delayed(const Duration(seconds: 2, milliseconds: 120));

      expect(critical.status.value, isA<OomStatusCritical>());
      expect(warning.status.value, isA<OomStatusWarning>());
      expect(safe.status.value, isA<OomStatusSafe>());

      critical.dispose();
      warning.dispose();
      safe.dispose();
    });

    test('assertCanLoad 内存充足 应 不抛', () async {
      final monitor = OomMonitor(_FakeMemoryDetector(8 * 1024 * 1024 * 1024));
      await monitor.assertCanLoad(
        _model('m', 688 * 1024 * 1024),
        embedModel: _model('e', 24 * 1024 * 1024),
      );
      monitor.dispose();
    });

    test('assertCanLoad 内存不足 应 抛 OomPrecheckException 含 MB 数值', () async {
      // 所需 ≈ 688MB*1.3 + 200MB ≈ 1094MB，可用仅 100MB → 应拒绝。
      final monitor = OomMonitor(_FakeMemoryDetector(100 * 1024 * 1024));
      Object? caught;
      try {
        await monitor.assertCanLoad(_model('m', 688 * 1024 * 1024));
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<OomPrecheckException>());
      expect((caught as OomPrecheckException).message, contains('MB'));
      monitor.dispose();
    });
  });

  group('gpuBackendFromDisplayName 显示名→枚举映射', () {
    test('Metal/Vulkan/CPU 应 映射为对应枚举', () {
      expect(CapabilityFacts.gpuBackendFromDisplayName('Metal'), GpuBackend.metal);
      expect(CapabilityFacts.gpuBackendFromDisplayName('Vulkan'), GpuBackend.vulkan);
      expect(CapabilityFacts.gpuBackendFromDisplayName('CPU'), GpuBackend.cpu);
    });

    test('大小写不敏感 CUDA/OpenCL/HIP/BLAS', () {
      expect(CapabilityFacts.gpuBackendFromDisplayName('cuda'), GpuBackend.cuda);
      expect(CapabilityFacts.gpuBackendFromDisplayName('OPENCL'), GpuBackend.opencl);
      expect(CapabilityFacts.gpuBackendFromDisplayName('Hip'), GpuBackend.hip);
      expect(CapabilityFacts.gpuBackendFromDisplayName('blas'), GpuBackend.blas);
    });

    test('未知值 应 回退 auto（引擎自动选择，不冒然判 CPU）', () {
      expect(CapabilityFacts.gpuBackendFromDisplayName('UnknownXXX'), GpuBackend.auto);
    });
  });
}
