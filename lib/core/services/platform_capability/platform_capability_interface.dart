import 'package:llamadart/llamadart.dart';

/// 平台能力检测抽象接口。
///
/// 业务层（如 [PlatformCapabilityDetector]）只依赖此接口，
/// 不感知 iOS/Android/桌面平台的实现差异。
abstract class PlatformCapability {
  /// 查询设备 GPU 后端与可用内存等事实。
  Future<CapabilityFacts> detect();

  /// 查询 [path] 所在卷的可用磁盘字节数。
  ///
  /// [path] 应为应用私有目录（由 path_provider 提供，天然位于沙盒内），
  /// 不接收任意用户输入路径。返回 0 表示查询失败（调用方应以 0 视为「空间不足」兜底）。
  ///
  /// **路径不存在处理**：
  /// 1. 如果 [path] 不存在，实现应向上回溯**一层**父目录（实际场景如 models
  ///    目录不存在时回溯到其必然存在的父级 support 目录）以查询所在卷空间。
  /// 2. 若连该父目录也不存在，则回落到默认目录（应用私有目录或根目录）。
  /// 3. 实现**不负责**创建目录，仅查询磁盘空间；创建由调用方负责。
  ///
  /// **调用方责任**：
  /// 在使用磁盘空间预检前，应确保目标目录已创建（如调用 `Directory(path).create(recursive: true)`），
  /// 以获得准确的路径所在卷的磁盘空间信息。
  Future<int> getFreeDiskBytes(String path);

  /// 查询系统当前可用（free）物理内存字节数。
  ///
  /// 与 [detect] 返回的 [CapabilityFacts.availableMemoryBytes] 语义不同：
  /// 桌面端后者取物理总内存作保守上界，而本方法返回真实可用内存
  /// （macOS `vm_stat` / Linux `MemAvailable` / Windows `wmic` / 移动端 availMem），
  /// 供 OOM 运行时监控（09-07）使用。
  Future<int> getAvailableMemoryBytes();
}

/// 设备事实（G1/OOM 预检的原材料）。
///
/// 由各平台实现（移动端走 MethodChannel，桌面走纯 Dart `device_info_plus`）采集，
/// 结果经 [PlatformCapabilityDetector] 裁决为 [LlmCapability]。
class CapabilityFacts {
  /// 当前可用内存（bytes），保守估计（用于 OOM 预检门控）。
  final int availableMemoryBytes;

  /// 设备物理总内存（bytes）。
  final int totalMemoryBytes;

  /// GPU 后端（metal / vulkan / cpu / auto 等），复用 llamadart 的 [GpuBackend]。
  final GpuBackend gpuBackend;

  /// 是否存在可用 GPU 加速后端（Metal / Vulkan）。
  final bool isGpuAvailable;

  /// 平台标识：ios / android / macos / windows / linux / web。
  final String platform;

  const CapabilityFacts({
    required this.availableMemoryBytes,
    required this.totalMemoryBytes,
    required this.gpuBackend,
    required this.isGpuAvailable,
    required this.platform,
  });

  /// 从 MethodChannel 返回的字典投影构造。
  factory CapabilityFacts.fromMap(Map<dynamic, dynamic> map) {
    final gpuBackendStr = map['gpuBackend'] as String? ?? 'cpu';
    return CapabilityFacts(
      availableMemoryBytes: map['availableMemoryBytes'] as int? ?? 0,
      totalMemoryBytes: map['totalMemoryBytes'] as int? ?? 0,
      gpuBackend: _gpuBackendFromString(gpuBackendStr),
      isGpuAvailable: map['isGpuAvailable'] as bool? ?? false,
      platform: map['platform'] as String? ?? 'unknown',
    );
  }

  /// 将 [GpuBackend] 序列化为字符串（供 MethodChannel 回传）。
  static String gpuBackendToString(GpuBackend backend) => switch (backend) {
        GpuBackend.metal => 'metal',
        GpuBackend.vulkan => 'vulkan',
        GpuBackend.cpu => 'cpu',
        GpuBackend.cuda => 'cuda',
        GpuBackend.blas => 'blas',
        GpuBackend.opencl => 'opencl',
        GpuBackend.hip => 'hip',
        GpuBackend.auto => 'auto',
      };

  /// 从字符串解析 [GpuBackend]（未知值回退为 [GpuBackend.auto]）。
  static GpuBackend _gpuBackendFromString(String value) => switch (value) {
        'metal' => GpuBackend.metal,
        'vulkan' => GpuBackend.vulkan,
        'cpu' => GpuBackend.cpu,
        'cuda' => GpuBackend.cuda,
        'blas' => GpuBackend.blas,
        'opencl' => GpuBackend.opencl,
        'hip' => GpuBackend.hip,
        _ => GpuBackend.auto,
      };

  /// 将 llamadart 加载后实际返回的显示名（如 'Metal'/'Vulkan'/'CPU'/'CUDA'）
  /// 映射回 [GpuBackend]。大小写不敏感，未知值回退为 [GpuBackend.auto]
  /// （引擎自动选择，不冒然判定为 CPU）。
  ///
  /// 用于模型加载完成后回写「引擎真实选中后端」，取代能力探测阶段的预测值。
  static GpuBackend gpuBackendFromDisplayName(String displayName) =>
      _gpuBackendFromString(displayName.toLowerCase());
}
