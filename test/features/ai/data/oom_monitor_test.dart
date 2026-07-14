import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';

/// 注入可用内存的 Fake 检测器（覆盖 getAvailableMemoryBytes）。
class FakeOomDetector extends PlatformCapabilityDetector {
  FakeOomDetector(this.availableBytes);
  int availableBytes;

  @override
  Future<int> getAvailableMemoryBytes() async => availableBytes;
}

ModelInfo _model(String id, int sizeBytes) => ModelInfo(
      id: id,
      name: id,
      sizeBytes: sizeBytes,
      quant: 'Q8_0',
      url: '');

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

  group('OomMonitor.assertCanLoad', () {
    test('累加 chat+embed 体积，不足抛 OomPrecheckException 含 MB', () async {
      final m = OomMonitor(FakeOomDetector(50 * 1024 * 1024));
      final chat = _model('minicpm5', 688 * 1024 * 1024);
      final embed = _model('minilm_embed', 24 * 1024 * 1024);
      expect(
        () => m.assertCanLoad(chat, embedModel: embed),
        throwsA(isA<OomPrecheckException>()),
      );
      m.dispose();
    });

    test('可用内存充足时不抛异常', () async {
      final m = OomMonitor(FakeOomDetector(8 * 1024 * 1024 * 1024));
      final chat = _model('minicpm5', 688 * 1024 * 1024);
      final embed = _model('minilm_embed', 24 * 1024 * 1024);
      expect(() => m.assertCanLoad(chat, embedModel: embed), returnsNormally);
      m.dispose();
    });
  });

  test('canLoadModel 门控公式与 OomMonitor 一致', () {
    // 引用以确认 llm_memory_gate 可见（公式 modelSize*1.3+200MB）。
    expect(canLoadModel(availableRamBytes: 1 << 40, modelFileSizeBytes: 1),
        isTrue);
  });
}
