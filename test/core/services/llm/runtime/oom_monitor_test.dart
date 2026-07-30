import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/runtime/oom_exception.dart';
import 'package:nebula_flutter/core/services/llm/runtime/oom_monitor.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';

/// 可调内存的 Fake detector：通过 [setMemory] 改变轮询返回值。
class FakeDetector implements PlatformCapability {
  int memoryBytes;
  int freeDisk = 1024;
  FakeDetector(this.memoryBytes);

  @override
  Future<CapabilityFacts> detect() async => CapabilityFacts(
        availableMemoryBytes: memoryBytes,
        totalMemoryBytes: 8 * 1024 * 1024 * 1024,
        gpuBackend: GpuBackend.cpu,
        isGpuAvailable: false,
        platform: 'macos',
      );

  @override
  Future<int> getFreeDiskBytes(String path) async => freeDisk;

  @override
  Future<int> getAvailableMemoryBytes() async => memoryBytes;
}

void main() {
  test('start() 前 onOom 不 emit', () async {
    final detector = FakeDetector(8 * 1024 * 1024 * 1024); // safe
    final monitor = OomMonitor(detector);
    final events = <OomEvent>[];
    final sub = monitor.onOom.listen(events.add);
    // 未 start，等待数秒不应有事件。
    await Future.delayed(const Duration(milliseconds: 300));
    expect(events, isEmpty);
    await sub.cancel();
    monitor.dispose();
  });

  test('start() 后内存跌破阈值 emit OomEvent', () async {
    final detector = FakeDetector(8 * 1024 * 1024 * 1024); // 初始 safe
    final monitor = OomMonitor(detector);
    final events = <OomEvent>[];
    final sub = monitor.onOom.listen(events.add);
    monitor.start();
    // 先建立 safe 基线（start 立即采样一次）。
    await Future.delayed(const Duration(milliseconds: 50));
    // 改为 critical（<80MB），等待至少一个 2s 周期触发跨阈 emit。
    detector.memoryBytes = 50 * 1024 * 1024;
    await Future.delayed(const Duration(milliseconds: 2300));
    expect(events, isNotEmpty);
    expect(events.last.severity, OomSeverity.critical);
    await sub.cancel();
    monitor.dispose();
  });

  test('stop() 后停止轮询', () async {
    final detector = FakeDetector(8 * 1024 * 1024 * 1024);
    final monitor = OomMonitor(detector);
    final events = <OomEvent>[];
    final sub = monitor.onOom.listen(events.add);
    monitor.start();
    await Future.delayed(const Duration(milliseconds: 100));
    monitor.stop();
    detector.memoryBytes = 50 * 1024 * 1024; // critical（但已 stop）
    await Future.delayed(const Duration(milliseconds: 300));
    // stop 后不应再 emit 新事件（之前 safe 也无跨阈事件，故仍空）。
    expect(events, isEmpty);
    await sub.cancel();
    monitor.dispose();
  });

  group('G4 OomException 结构（Phase 1a Nyquist 补测）', () {
    test('携带 severity / availableBytes / message', () {
      final e = OomException(OomSeverity.critical, 4 * 1024 * 1024);
      expect(e.severity, OomSeverity.critical);
      expect(e.availableBytes, 4 * 1024 * 1024);
      expect(e.message, contains('critical'));
      expect(e.message, contains('4MB'));
      expect(e, isA<Exception>());
      expect(e.toString(), e.message);
    });
  });
}
