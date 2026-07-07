/// RAM 门控（OOM 预检）。
///
/// 在调用 [LlmEngineChannel.load] 之前，先用 [canLoadModel] 判定设备空闲内存
/// 是否足以容纳目标模型，避免误报 Supported 导致原生 OOM 杀进程（AI-SPEC G1 / D4）。
///
/// 公式保守：`required = modelFileSize * 1.3 + 200MB`，其中 200MB 为安全余量。
library;

/// 模型文件体积到运行时内存的膨胀系数（权重 + KV 缓存等）。
const double _modelMemoryMultiplier = 1.3;

/// 加载模型所需的固定安全余量（字节）。
const int _safetyMarginBytes = 200 * 1024 * 1024; // 200 MB

/// 判定当前可用内存是否足以加载指定模型。
///
/// [availableRamBytes] 为设备当前可用 RAM（由 Phase 8 通过平台能力采集）。
/// [modelFileSizeBytes] 为 GGUF 模型文件体积。
///
/// 返回 true 表示内存充足，可安全调用 `load()`；false 表示应拒绝加载，
/// 引导用户走云端/降级路径。
bool canLoadModel({
  required int availableRamBytes,
  required int modelFileSizeBytes,
}) {
  final requiredBytes =
      (modelFileSizeBytes * _modelMemoryMultiplier).toInt() +
      _safetyMarginBytes;
  return availableRamBytes >= requiredBytes;
}
