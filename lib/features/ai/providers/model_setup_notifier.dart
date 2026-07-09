import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/llm/llm_capability.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../../../core/services/platform_capability/platform_capability_detector.dart';
import '../../../core/utils/nebula_logger.dart';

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
  const ModelSetupSupported();
}

/// 模型设置页 Notifier（页面级，autoDispose）。
///
/// **构造即检测**：[build] 同步返回 [ModelSetupInitial]，并通过
/// `unawaited(_checkCapability())` 在 Notifier 构造时异步 kickoff
/// 检测（B2 合规：副作用在 ViewModel build() 内完成，页面不触发）。
/// UI 仅 `ref.watch(modelSetupNotifierProvider)`，不持有 Notifier。
class ModelSetupNotifier extends Notifier<ModelSetupState> {
  static final _log = NebulaLogger('ModelSetup');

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
        case LlmSupported():
          // 能力通过 → 进一步 probe 原生运行时是否可加载（CONTEXT D-04）。
          _log.info('设备支持端侧推理，进一步 probe 原生运行时');
          await _probeNativeRuntime();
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
  /// 当前 Phase 7 尚无模型文件，仅尝试 [LlmEngineChannel.load] 链路；
  /// 加载失败（无模型 / 原生链接失败）→ [ModelSetupUnavailable] 带具体原因。
  Future<void> _probeNativeRuntime() async {
    try {
      final channel = ref.read(llmEngineChannelProvider);
      // 无可用模型路径，仅验证通道可构造即视为引擎就绪（Phase 8 补模型加载）。
      if (channel.isReady) {
        _log.info('原生运行时 probe: Supported (引擎已就绪)');
        state = const ModelSetupSupported();
      } else {
        // 引擎未加载模型：诚实标记 Unavailable（不假装 Supported）。
        _log.info('原生运行时 probe: Unavailable (设备无可用模型文件)');
        state = const ModelSetupUnavailable(
          '设备上暂无可用模型文件（Engine 未加载）',
        );
      }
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
