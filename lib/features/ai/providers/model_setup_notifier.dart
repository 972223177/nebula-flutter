import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// 模型设置页状态（SINGLE source of truth，UI 仅 `ref.watch`）。
///
/// 覆盖构造即检测的四个稳定态：
/// - [ModelSetupInitial] / [ModelSetupChecking]：加载中
/// - [ModelSetupUnsupported]：设备明确不支持（含具体原因）
/// - [ModelSetupSupported]：设备支持（Phase 8 填充完整 UI）
/// - [ModelSetupUnavailable]：推理引擎加载失败 / 无模型文件（含具体原因，不静默降级）
sealed class ModelSetupState {
  const ModelSetupState();
}

/// 初始态（Notifier 构造瞬间，检测尚未落定）。
class ModelSetupInitial extends ModelSetupState {
  const ModelSetupInitial();
}

/// 检测进行中。
class ModelSetupChecking extends ModelSetupState {
  const ModelSetupChecking();
}

/// 设备能力不支持（[PlatformCapabilityDetector] → [LlmUnsupported]）。
class ModelSetupUnsupported extends ModelSetupState {
  /// 不支持的具体原因（INFRA-05 诚实说明页直接展示）。
  final String reason;

  const ModelSetupUnsupported(this.reason);
}

/// 推理引擎加载失败 / 无可用模型文件（CONTEXT D-04，不静默降级）。
class ModelSetupUnavailable extends ModelSetupState {
  /// 失败的具体原因。
  final String errorDetail;

  const ModelSetupUnavailable(this.errorDetail);
}

/// 设备支持端侧推理（Phase 8 填充完整模型设置 UI）。
class ModelSetupSupported extends ModelSetupState {
  /// 实际运行后端：GPU 加速为 vulkan/metal，否则为 cpu 降级模式。
  /// 供支持页据以提示「CPU 模式性能较慢」。
  final GpuBackend gpuType;

  const ModelSetupSupported(this.gpuType);
}

/// 模型设置页 Notifier（页面级，autoDispose）。
///
/// **构造即检测**：[build] 同步返回 [ModelSetupInitial]，并通过
/// `unawaited(_checkCapability())` 在 Notifier 构造时异步 kickoff
/// 检测（B2 合规：副作用在 ViewModel build() 内完成，页面不触发）。
/// UI 仅 `ref.watch(modelSetupNotifierProvider)`，不持有 Notifier。
class ModelSetupNotifier extends Notifier<ModelSetupState> {
  static final _log = const NebulaLogger('ModelSetup');

  @override
  ModelSetupState build() {
    // M6：build 必须同步返回初始值，检测异步 kickoff 不阻塞返回值。
    _log.info('ModelSetup Notifier 构造，启动设备能力探测');
    unawaited(_checkCapability());
    return const ModelSetupInitial();
  }

  /// 检测设备能力并派生状态（私有，仅被 [build] 与 [retry] 调用）。
  ///
  /// [LlmUnsupported] → [ModelSetupUnsupported(reason)]；
  /// [LlmSupported] → [ModelSetupSupported]；
  /// 异常 → [ModelSetupUnavailable]（不静默降级，AI-SPEC D2）。
  /// 在途检测守卫：避免 [build] 与 [retry] 并发触发重复检测，
  /// 以及旧检测结果覆盖新结果（WR-03）。
  bool _checking = false;

  Future<void> _checkCapability() async {
    if (_checking) return;
    _checking = true;
    try {
      state = const ModelSetupChecking();
      _log.info('探测设备 LLM 能力...');
      final cap =
          await ref.read(platformCapabilityDetectorProvider).detect();
      // 检测为异步：期间页面可能已退出（provider 卸载），先判挂载避免
      // UnmountedRefException（与 smart_reply_provider 同款修复）。
      if (!ref.mounted) return;
      switch (cap) {
        case LlmUnsupported(:final reason):
          _log.info('设备不支持端侧推理: $reason');
          state = ModelSetupUnsupported(reason);
        case LlmSupported(:final gpuType):
          // 能力通过 → 进一步 probe 原生运行时是否可加载（CONTEXT D-04）。
          _log.info('设备支持端侧推理（运行后端: $gpuType），进一步 probe 原生运行时');
          await _probeNativeRuntime(gpuType);
        case LlmCapabilityUnknown():
          // 兜底：detect() 理论必返回 Supported/Unsupported；
          // 若返回 Unknown，诚实标记为 Unavailable（不静默，亦不无限轮询）。
          state = const ModelSetupUnavailable('设备能力探测结果未知');
      }
    } catch (e) {
      state = ModelSetupUnavailable('$e');
    } finally {
      _checking = false;
    }
  }

  /// 验证 llamadart 原生运行时可加载（最小 probe）。
  ///
  /// 仅确认原生库已正确链接（引擎对象可构造）；**不要求已加载模型**。
  /// 无模型是 Phase 8 模型管理页的**正常初始态**——该页在 [ModelSetupSupported]
  /// 下展示下载入口，由用户下载/导入模型；模型加载是后续 [ModelManager] 的独立
  /// 流程，不在此门控。若原生库缺失导致引擎构造失败，则诚实标记 [ModelSetupUnavailable]。
  Future<void> _probeNativeRuntime(GpuBackend gpuType) async {
    try {
      // 仅确认原生库已正确链接：ref.read 触发引擎构造，构造失败会被 catch 捕获；
      // 能到达此处即引擎就绪。是否「已加载模型」不在此门控——无模型是 Phase 8
      // 模型管理页的正常初始态，由下载 UI 负责补充。
      ref.read(llmEngineChannelProvider);
      _log.info('原生运行时 probe: Supported (引擎就绪，等待模型下载/加载)');
      state = ModelSetupSupported(gpuType);
    } catch (e) {
      _log.warning('原生运行时 probe 失败: $e');
      state = ModelSetupUnavailable('llamadart 原生运行时加载失败：$e');
    }
  }

  /// 重试检测：清空能力缓存后重跑（CONTEXT D-03 懒缓存语义 + AI-SPEC D2/D3）。
  Future<void> retry() async {
    if (_checking) return; // 去重在途检测，避免并发竞态（WR-03）
    ref.read(platformCapabilityDetectorProvider).invalidateCache();
    await _checkCapability();
  }
}
