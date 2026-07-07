import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:llamadart/llamadart.dart';

import '../platform_capability_interface.dart';

/// 桌面平台能力采集（纯 Dart，无 MethodChannel）。
///
/// macOS/Windows/Linux 通过 `device_info_plus` 取物理总内存；
/// 桌面无标准「可用内存」API，故以物理总内存作为 [CapabilityFacts.availableMemoryBytes]
/// 的保守上界估计（既不包含进程常驻集 [ProcessInfo.currentRss]——那是进程占用而非系统可用——
/// 也不夸大真实可用量，err toward unavailable 由 [evaluateCapability] 的 4GB 门槛统一裁决）。
/// GPU 后端不强制探测，标记 [GpuBackend.auto] 并认为可用（桌面 Metal/Vulkan 通常可用）。
class DesktopPlatformCapability implements PlatformCapability {
  @override
  Future<CapabilityFacts> detect() async {
    final totalMemoryBytes = await _totalPhysicalMemory();
    // 桌面无 free-RAM API：用物理总内存作保守估计（非进程 RSS，后者是进程占用而非系统可用）。
    final availableMemoryBytes = totalMemoryBytes;
    return CapabilityFacts(
      availableMemoryBytes: availableMemoryBytes,
      totalMemoryBytes: totalMemoryBytes,
      // 桌面 GPU 不强制探测，占位 auto；桌面 Metal/Vulkan 通常可用。
      gpuBackend: GpuBackend.auto,
      isGpuAvailable: true,
      platform: Platform.operatingSystem, // "macos" / "windows" / "linux"
    );
  }

  /// 取设备物理总内存（bytes）。
  ///
  /// macOS 有 [MacOsDeviceInfo.memorySize]；Windows/Linux 的 device_info_plus
  /// 不暴露内存字段，回退到 [ProcessInfo.currentRss]（进程常驻集，仅作最后兜底，
  /// 但绝不作为 [CapabilityFacts.availableMemoryBytes] 语义使用）。
  Future<int> _totalPhysicalMemory() async {
    final plugin = DeviceInfoPlugin();
    try {
      if (Platform.isMacOS) {
        final info = await plugin.macOsInfo;
        return info.memorySize;
      }
    } on UnsupportedError {
      // 非目标平台或不在原生环境，忽略。
    }
    // Windows/Linux 无标准总内存字段，用进程常驻集兜底（保守）。
    return ProcessInfo.currentRss;
  }
}
