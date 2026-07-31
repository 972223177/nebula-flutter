import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';

/// 桌面平台能力采集器日志器。
final _log = const NebulaLogger('PlatformCapabilityDesktop');

/// 桌面平台能力采集（纯 Dart，无 MethodChannel）。
///
/// 物理总内存来源：macOS/Windows 走 `device_info_plus`，Linux 走 `/proc/meminfo`，
/// 桌面无标准「可用内存」API，故以物理总内存作为 [CapabilityFacts.availableMemoryBytes]
/// 的保守上界估计（非进程常驻集 [ProcessInfo.currentRss]——那是进程占用而非系统可用，
/// 绝不能当作物理内存语义使用）。err toward unavailable 由 [evaluateCapability] 的 4GB 门槛统一裁决。
/// GPU 后端不强制探测，标记 [GpuBackend.auto] 并认为可用（桌面 Metal/Vulkan 通常可用）。
///
/// 口径说明：桌面端 [CapabilityFacts.availableMemoryBytes] 取物理总内存（保守上界），
/// 与移动端 [AndroidPlatformCapability]/[IosPlatformCapability] 使用「可用内存」
/// （availMem / physicalMemory*0.8）口径不同；OOM 预检需结合系数理解来源。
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

  @override
  Future<int> getFreeDiskBytes(String path) async {
    try {
      // 桌面均支持 `df`；`-k` 输出以 1024 字节为单位的「Available」列。
      // 如果路径不存在，使用父目录或根目录
      var targetPath = path;
      final dir = Directory(path);
      if (!await dir.exists()) {
        final parent = dir.parent;
        if (await parent.exists()) {
          targetPath = parent.path;
        } else {
          // 如果父目录也不存在，使用根目录
          targetPath = Platform.isWindows ? 'C:\\' : '/';
        }
      }
      
      final result = await Process.run('df', ['-k', targetPath]);
      if (result.exitCode != 0) {
        _log.warning('df 查询失败 (exit=${result.exitCode}): ${result.stderr}');
        return 0;
      }
      final lines = (result.stdout as String).split('\n');
      if (lines.length < 2) return 0;
      final cols =
          lines[1].split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
      // df -k 列序: Filesystem | 1024-blocks | Used | Available | Capacity | Mounted
      if (cols.length < 4) return 0;
      final availableKb = int.tryParse(cols[3]) ?? 0;
      return availableKb * 1024;
    } on Object catch (e) {
      _log.warning('getFreeDiskBytes 异常: $e');
      return 0;
    }
  }

  @override
  Future<int> getAvailableMemoryBytes() async {
    if (Platform.isMacOS) return _macosAvailableMemory();
    if (Platform.isLinux) return _linuxAvailableMemory();
    if (Platform.isWindows) return _windowsAvailableMemory();
    throw UnsupportedError(
      '桌面平台（${Platform.operatingSystem}）可用内存采集不可用',
    );
  }

  /// macOS 真实可用内存：`vm_stat` 解析 Pages free + inactive + speculative，
  /// 乘以页大小（默认 4096）。区别于 [detect] 使用的物理总内存。
  Future<int> _macosAvailableMemory() async {
    try {
      final result = await Process.run('vm_stat', const []);
      if (result.exitCode != 0) {
        _log.warning('vm_stat 失败 (exit=${result.exitCode}): ${result.stderr}');
        return 0;
      }
      final lines = (result.stdout as String).split('\n');
      var pageSize = 4096;
      var freePages = 0;
      var inactivePages = 0;
      var speculativePages = 0;
      for (final line in lines) {
        // 页大小在首行标题内：`... (page size of 16384 bytes)`（大小写不定）。
        final ps = RegExp(r'page size of (\d+) bytes', caseSensitive: false)
            .firstMatch(line);
        if (ps != null) {
          pageSize = int.parse(ps.group(1)!);
          continue;
        }
        if (line.startsWith('Pages free:')) {
          freePages = _parseVmStatPages(line);
        } else if (line.startsWith('Pages inactive:')) {
          inactivePages = _parseVmStatPages(line);
        } else if (line.startsWith('Pages speculative:')) {
          speculativePages = _parseVmStatPages(line);
        }
      }
      return (freePages + inactivePages + speculativePages) * pageSize;
    } on Object catch (e) {
      _log.warning('vm_stat 异常: $e');
      return 0;
    }
  }

  /// 解析 `Pages free:  4916.` 行的页数：标签含空格（`Pages free:` 两词），
  /// 数值恒在行末，故取行尾数字（去掉尾随的 `.`），不能按固定列索引取。
  int _parseVmStatPages(String line) {
    final m = RegExp(r'(\d+)\.?\s*$').firstMatch(line);
    if (m != null) return int.tryParse(m.group(1)!) ?? 0;
    return 0;
  }

  /// Linux 真实可用内存：`/proc/meminfo` 的 `MemAvailable`（kB）→ ×1024。
  Future<int> _linuxAvailableMemory() async {
    try {
      final content = await File('/proc/meminfo').readAsString();
      for (final line in content.split('\n')) {
        if (line.startsWith('MemAvailable:')) {
          final cols =
              line.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
          if (cols.length >= 2) return int.parse(cols[1]) * 1024;
        }
      }
    } on Object catch (e) {
      _log.warning('MemAvailable 解析失败: $e');
    }
    return 0;
  }

  /// Windows 可用内存：`Get-CimInstance Win32_OperatingSystem` 的
  /// `FreePhysicalMemory`（KB）→ ×1024 为 bytes。
  ///
  /// 优先用 PowerShell（`wmic` 已在 Windows 11 24H2 / Server 2025 移除）。
  /// PowerShell 不可用时回退到 App 级常驻集 [ProcessInfo.currentRss]
  /// （仅作 App 级 OOM 信号，口径不同于系统可用，注释说明）。
  Future<int> _windowsAvailableMemory() async {
    try {
      final result = await Process.run('powershell', const [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory'
      ]);
      if (result.exitCode == 0) {
        final kb = int.tryParse(
          (result.stdout as String).replaceAll(RegExp(r'\D'), ''),
        );
        if (kb != null && kb > 0) return kb * 1024;
      } else {
        _log.warning(
          'Get-CimInstance FreePhysicalMemory 失败 '
          '(exit=${result.exitCode}): ${result.stderr}',
        );
      }
    } on Object catch (e) {
      _log.warning('PowerShell FreePhysicalMemory 失败: $e');
    }
    return ProcessInfo.currentRss;
  }

/// 取设备物理总内存（bytes）。
///
/// 各桌面端可靠来源：
/// - macOS：`device_info_plus` 的 [MacOsDeviceInfo.memorySize]（bytes）；
/// - Windows：`device_info_plus` 的 [WindowsDeviceInfo.systemMemoryInMegabytes]
///   （MB，内部走 Win32 `GetPhysicallyInstalledSystemMemory`，即物理已安装内存）；
/// - Linux：`/proc/meminfo` 的 `MemTotal`（纯 Dart 可读，可靠，无需原生）。
///
/// 三端均能拿到可靠物理内存。仅当某端 API 调用抛 [UnsupportedError] 等异常时，
/// 才诚实交由上层 [PlatformCapabilityDetector] 降级为 [LlmUnsupported]
/// （err toward unavailable，而非伪造进程 RSS 误导裁决）。
Future<int> _totalPhysicalMemory() async {
  final plugin = DeviceInfoPlugin();
  try {
    if (Platform.isMacOS) {
      final info = await plugin.macOsInfo;
      return info.memorySize;
    }
    if (Platform.isWindows) {
      final info = await plugin.windowsInfo;
      return info.systemMemoryInMegabytes * 1024 * 1024;
    }
  } on UnsupportedError {
    // 非目标平台或不在原生环境，忽略后走下方 Linux / 兜底路径。
  }
  if (Platform.isLinux) {
    return _linuxPhysicalMemory();
  }
  // 未知桌面平台：无可靠物理内存来源，诚实失败。
  throw UnsupportedError(
    '桌面平台（${Platform.operatingSystem}）物理内存采集不可用',
  );
}

/// 解析 Linux `/proc/meminfo` 的 `MemTotal` 行，返回物理总内存（bytes）。
///
/// `/proc/meminfo` 是 Linux 内核伪文件，单位为 kB，`MemTotal` 即物理内存总量；
/// 纯 Dart `File` 读取，不依赖任何原生通道。解析失败（文件缺失/格式异常）
/// 一律抛 [UnsupportedError]，交由上层诚实降级。
Future<int> _linuxPhysicalMemory() async {
  try {
    final content = await File('/proc/meminfo').readAsString();
    for (final line in content.split('\n')) {
      if (line.startsWith('MemTotal:')) {
        // 形如 "MemTotal:       16384000 kB"
        final number = line.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
        if (number.length >= 2) {
          final kb = int.parse(number[1]);
          return kb * 1024;
        }
      }
    }
  } on Object {
    // 读取或解析失败：文件缺失、格式异常、非数字等，统一诚实失败。
  }
  throw UnsupportedError('无法解析 /proc/meminfo 的 MemTotal');
}
}
