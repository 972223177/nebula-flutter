import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';

/// 模型加载控制器抽象（可测性接缝，reconciliation #6）。
///
/// [LocalLlmResourceManager] 不直接依赖具类 [ModelManager]，而是依赖本抽象，
/// 使测试可用 [FakeLlmModelController] 记录 load/unload 调用序与当前槽位，无需
/// 加载真实模型。[ModelManager] 已实现本抽象全部方法，直接 `implements`
/// （非破坏性）。
abstract class LlmModelController {
  /// 将 [model] 加载到 [slot]（[contextSize] 上下文窗口，默认 2048）。
  Future<void> load(
    ModelInfo model, {
    required ModelSlot slot,
    int contextSize = 2048,
  });

  /// 卸载当前加载的模型（引用计数归零时释放原生资源）。
  void unload();

  /// 仅卸载指定 [slot]（单槽语义）：只递减该槽引用计数，计数归零才释放其原生
  /// 资源，不影响对端槽。供 [LocalLlmResourceManager] 仅释放其激活槽位，避免
  /// 无参 [unload] 同时递减双槽（F-03 修复）。
  void unloadSlot(ModelSlot slot);

  /// 是否有已加载且就绪的模型。
  bool get isReady;
}
