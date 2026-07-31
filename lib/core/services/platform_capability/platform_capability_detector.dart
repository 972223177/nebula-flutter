import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/platform_capability/desktop/platform_capability_desktop.dart';
import 'package:nebula_flutter/core/services/platform_capability/mobile/platform_capability_android.dart';
import 'package:nebula_flutter/core/services/platform_capability/mobile/platform_capability_ios.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';

/// 内存门槛（bytes）：低于此值视为不支持端侧推理（AI-SPEC D1 / Pitfall 1）。
const int _minSupportedMemoryBytes = 4 * 1024 * 1024 * 1024; // 4GB

/// 平台能力调度器：聚合各平台 [CapabilityFacts] 并诚实裁决 [LlmCapability]。
///
/// 结果设备级不变，首次检测后缓存（CONTEXT D-03）。Web 主动排除。
/// 裁决严格 err toward unavailable：误报优于漏报（AI-SPEC D1）。
class PlatformCapabilityDetector {
  CapabilityFacts? _cachedFacts;

  /// 平台能力实现实例（懒创建且全程复用，保证 impl 级 [_cachedFacts] 跨调用持久，
  /// 避免 OOM 2s 轮询每次新建 impl → 缓存失效 → 反复触发全量检测并打印日志）。
  PlatformCapability? _impl;

  static final _log = const NebulaLogger('PlatformCapabilityDetector');

  /// 主入口：检测并裁决设备是否支持端侧 LLM 推理。
  ///
  /// 优先级：缓存直读 → Web 排除 → 按平台选实现 → 超时保护 → 诚实裁决。
  /// 任何检测异常均返回 [LlmUnsupported]（不静默降级，AI-SPEC D2）。
  Future<LlmCapability> detect() async {
    if (_cachedFacts != null) {
      return evaluateCapability(_cachedFacts!);
    }

    // R3：Web 平台主动排除（无 dart:isolate）。
    if (kIsWeb) {
      return const LlmUnsupported('Web 平台不支持本地推理');
    }

    try {
      final impl = _selectImplementation();
      final facts = await impl.detect().timeout(const Duration(seconds: 5));
      _cachedFacts = facts;
      return evaluateCapability(facts);
    } catch (e) {
      // 检测失败：明确原因，绝不返回 Supported。
      _log.warning('设备能力检测失败: $e');
      return LlmUnsupported('设备能力检测失败：$e');
    }
  }

  /// 按平台选择采集实现（懒创建并缓存单例，供 [detect]/[detectFacts]/
  /// [getAvailableMemoryBytes]/[getFreeDiskBytes] 复用同一实例，使其 [_cachedFacts]
  /// 在 App 生命周期内只采集一次，彻底消除 OOM 2s 轮询重复检测日志）。
  PlatformCapability _selectImplementation() =>
      _impl ??= _createImplementation();

  PlatformCapability _createImplementation() {
    if (Platform.isIOS) return IosPlatformCapability();
    if (Platform.isAndroid) return AndroidPlatformCapability();
    return DesktopPlatformCapability();
  }

  /// 清空缓存（供 retry 调用）。
  void invalidateCache() {
    _cachedFacts = null;
    _impl = null;
    _log.info('平台能力缓存已清空');
  }

  /// 透传：返回原始字节级 [CapabilityFacts]（含 [CapabilityFacts.availableMemoryBytes]
  /// / [CapabilityFacts.totalMemoryBytes] 字节精度）。
  ///
  /// **注意**：[detect] 返回的是已裁决的 [LlmCapability]（[LlmSupported] 仅暴露 MB 级
  /// [LlmSupported.totalRamMB]，丢失字节精度）。内存门控与 RAM 路由需要原始字节，
  /// 必须调本方法而非 [detect]。
  ///
  /// **缓存同 [detect]**：设备能力是设备级静态事实，[CapabilityFacts] 应在整个 App
  /// 生命周期内只采集一次。本方法复用 [_cachedFacts]，避免 [load] / [getDefaultModelId]
  /// 每次调用都重跑原生检测（MethodChannel / vm_stat / device_info_plus）。
  /// 实时可用内存不在此缓存——由刻意不缓存的 [getAvailableMemoryBytes] 提供。
  Future<CapabilityFacts> detectFacts() async {
    if (_cachedFacts != null) return _cachedFacts!;
    final facts =
        await _selectImplementation().detect().timeout(const Duration(seconds: 5));
    _cachedFacts = facts;
    return facts;
  }

  /// 查询应用私有目录所在卷的可用磁盘字节数（下载前空间预检）。
  ///
  /// 不缓存——磁盘空间易变。详见 [PlatformCapability.getFreeDiskBytes]。
  Future<int> getFreeDiskBytes(String path) =>
      _selectImplementation().getFreeDiskBytes(path);

  /// 查询系统当前可用（free）物理内存字节数。
  ///
  /// 优先复用 [_cachedFacts]（设备级静态事实，移动端原生可用内存为 0.8×物理内存常量，
  /// 桌面端各有实时实现）；仅当尚未检测过时回退到平台实现的实时采集，避免 OomMonitor
  /// （09-07）2s 轮询反复触发全量 [detect] 并打印日志。
  /// 语义与 [detectFacts] 的 [CapabilityFacts.availableMemoryBytes] 不同——桌面端后者为
  /// 物理总内存（保守上界），本方法返回真实可用内存，供 OOM 三态判定使用。
  Future<int> getAvailableMemoryBytes() async {
    if (_cachedFacts != null) return _cachedFacts!.availableMemoryBytes;
    return _selectImplementation().getAvailableMemoryBytes();
  }
}

/// 诚实裁决（包级函数，便于单测直接调用，无需反射私有方法）。
///
/// 门槛（err toward unavailable）：
/// 1. 可用内存 < 4GB → Unsupported（含具体 GB 说明）
/// 2. 其余情况一律 Supported：端侧推理至少有 CPU 后端兜底
///    （arm64 构建内置 7 个 libggml-cpu-* 变体，覆盖 armv8.0~armv9.2，
///    ggml 在缺 Metal/Vulkan 时自动回退 CPU）。GPU（Metal/Vulkan）仅作为
///    加速项，不再作为硬性门槛，避免把不支持 Vulkan 1.1 的机型错误挡在门外。
/// 3. Supported(gpuType, totalRamMB)：gpuType 反映实际运行后端
///    （GPU 加速为 vulkan/metal，否则为 cpu 降级模式）。
LlmCapability evaluateCapability(CapabilityFacts facts) {
  // 内存门槛：以可用内存保守估计（err toward unavailable）。
  if (facts.availableMemoryBytes < _minSupportedMemoryBytes) {
    final gb = facts.availableMemoryBytes / (1024 * 1024 * 1024);
    return LlmUnsupported(
      '内存不足：需至少 4GB，当前 ${gb.toStringAsFixed(1)}GB',
    );
  }

  // CPU 后端始终内置，端侧推理在任意 arm64 设备均可运行（仅性能降级）。
  // 因此不再以「无 GPU 加速」判为 Unsupported；仅据实际可用后端标记运行模式，
  // 业务层可据此向用户提示「CPU 模式（性能较慢）」。
  final backend = facts.isGpuAvailable ? facts.gpuBackend : GpuBackend.cpu;
  return LlmSupported(
    backend,
    facts.totalMemoryBytes ~/ (1024 * 1024),
  );
}
