import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/platform_capability/desktop/platform_capability_desktop.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_download_repository.dart';

/// 手写 FakePlatformCapability（不依赖 mockito）：getFreeDiskBytes 返回注入值。
class _FakePlatformCapability implements PlatformCapability {
  /// 注入的可用磁盘字节数。
  int freeDisk = 0;

  @override
  Future<CapabilityFacts> detect() async => const CapabilityFacts(
        availableMemoryBytes: 8 * 1024 * 1024 * 1024,
        totalMemoryBytes: 8 * 1024 * 1024 * 1024,
        gpuBackend: GpuBackend.auto,
        isGpuAvailable: true,
        platform: 'android',
      );

  @override
  Future<int> getFreeDiskBytes(String path) async => freeDisk;

  @override
  Future<int> getAvailableMemoryBytes() async => 0;
}

void main() {
  group('磁盘空间预检', () {
    test('getFreeDiskBytes 返回注入字节 应 等于期望值', () async {
      final fake = _FakePlatformCapability()..freeDisk = 123456;
      expect(await fake.getFreeDiskBytes('/tmp'), 123456);
    });

    test('预检 freeBytes >= size*1.2 应 通过', () {
      // required=1024 → 阈值 1228.8；freeBytes=1300 满足。
      expect(isDiskSpaceSufficient(1300, 1024), isTrue);
    });

    test('预检 freeBytes < size*1.2 应 拒绝', () {
      // required=1024 → 阈值 1228.8；freeBytes=1000 不足。
      expect(isDiskSpaceSufficient(1000, 1024), isFalse);
    });

    test('DesktopPlatformCapability.getFreeDiskBytes 应 返回非负 int', () async {
      // 真实调用 df -k（macOS/桌面原生支持）；失败路径返回 0，验证契约稳定。
      final desk = DesktopPlatformCapability();
      final result = await desk.getFreeDiskBytes(Directory.systemTemp.path);
      expect(result, isA<int>());
      expect(result, greaterThanOrEqualTo(0));
    });
  });
}
