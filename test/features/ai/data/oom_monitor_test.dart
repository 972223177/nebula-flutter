import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';

/// 注入可用内存的 Fake 检测器（覆盖 getAvailableMemoryBytes）。
class FakeOomDetector extends PlatformCapabilityDetector {
  FakeOomDetector(this.availableBytes);
  int availableBytes;

  @override
  Future<int> getAvailableMemoryBytes() async => availableBytes;
}

void main() {
  group('OomMonitor 三态', () {
    test('可用 500MB -> Safe', () async {
      final m = OomMonitor(FakeOomDetector(500 * 1024 * 1024));
      await Future.delayed(const Duration(milliseconds: 2100));
      expect(m.status.value, isA<OomStatusSafe>());
      m.dispose();
    });

    test('可用 100MB -> Warning', () async {
      final m = OomMonitor(FakeOomDetector(100 * 1024 * 1024));
      await Future.delayed(const Duration(milliseconds: 2100));
      expect(m.status.value, isA<OomStatusWarning>());
      m.dispose();
    });

    test('可用 50MB -> Critical', () async {
      final m = OomMonitor(FakeOomDetector(50 * 1024 * 1024));
      await Future.delayed(const Duration(milliseconds: 2100));
      expect(m.status.value, isA<OomStatusCritical>());
      m.dispose();
    });
  });

  test('canLoadModel 门控公式（llm_memory_gate 可见性）', () {
    // 引用以确认 llm_memory_gate 可见（公式 modelSize*1.3+200MB）。
    expect(canLoadModel(availableRamBytes: 1 << 40, modelFileSizeBytes: 1),
        isTrue);
  });
}
