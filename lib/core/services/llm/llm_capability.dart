import 'package:llamadart/llamadart.dart';

/// 设备是否支持端侧 LLM 推理的三态判定。
///
/// 由 [PlatformCapabilityDetector] 诚实裁决（AI-SPEC D1：err toward unavailable）。
/// 业务层（Phase 8 ModelProvider / INFRA-05 说明页）消费此 sealed 状态，
/// 不在非 `Supported`  verdict 下尝试模型加载。
sealed class LlmCapability {
  const LlmCapability();
}

/// 设备支持端侧推理。
class LlmSupported extends LlmCapability {
  /// 可用 GPU 后端类型（metal / vulkan / cpu 等）。
  final GpuBackend gpuType;

  /// 设备总内存（MB）。
  final int totalRamMB;

  const LlmSupported(this.gpuType, this.totalRamMB);
}

/// 设备不支持端侧推理，附具体原因（INFRA-05 诚实说明页直接展示）。
class LlmUnsupported extends LlmCapability {
  /// 不支持的具体原因（如内存不足、无 Metal/Vulkan）。
  final String reason;

  const LlmUnsupported(this.reason);
}

/// 能力尚未探测（Phase 7 仅作为占位与加载态）。
class LlmCapabilityUnknown extends LlmCapability {
  const LlmCapabilityUnknown();
}

/// [LlmCapability] 三态的轻量枚举，供 `llmCapabilityStatusProvider` 派生使用。
enum LlmCapabilityStatus {
  /// 已确认支持。
  supported,

  /// 已确认不支持。
  unsupported,

  /// 尚未探测。
  unknown,
}
