import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:llamadart/llamadart.dart';

import '../platform_capability_interface.dart';

/// 桌面平台能力采集（纯 Dart，无 MethodChannel）。
///
/// macOS/Windows/Linux 通过 `device_info_plus` 取物理总内存；
/// 可用内存无标准 API，保守取进程常驻集（[ProcessInfo.currentRss]）作为下界估计，
/// 倾向 unavailable（AI-SPEC D1）。GPU 后端不强制探测，标记 [GpuBackend.auto]
/// 并认为可用（桌面 Metal/Vulkan 通常可用）。
class DesktopPlatformCapability implements PlatformCapability {
  @override
  Future<CapabilityFacts> detect() async {
    final totalMemoryBytes = await _totalPhysicalMemory();
    // 可用内存无标准 API：保守以进程常驻集为下界（err toward unavailable）。
    final availableMemoryBytes = ProcessInfo.currentRss;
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
  /// 不暴露内存字段，回退到进程常驻集（保守）。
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
    // Windows/Linux 无标准总内存字段，用进程常驻集保守回退。
    return ProcessInfo.currentRss;
  }
}
