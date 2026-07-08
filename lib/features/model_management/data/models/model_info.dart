/// 端侧模型领域模型（Phase 8 下载链路）。
///
/// 仅描述元数据与本地落盘命名，不持有任何推理/加载逻辑。
/// 模型权重实体文件（.gguf）由 [ModelDownloadRepository] / [ModelStorageRepository] 管理。
library;

/// 单个端侧模型的描述。
///
/// [url] 来自 ModelScope 固定 resolve 地址（D-01 单源，禁止拼接外部输入）。
class ModelInfo {
  /// 模型唯一标识（如 `'minicpm5'` / `'qwen3'`）。
  final String id;

  /// 展示名（如 `'MiniCPM5-1B'`）。
  final String name;

  /// 权重文件总字节数（用于进度、速度、空间预检）。
  final int sizeBytes;

  /// 量化方案展示名（如 `'Q4_K_M'` / `'Q8_0'`）。
  final String quant;

  /// ModelScope 固定下载地址（D-01 单源，写死，禁止拼接外部输入）。
  final String url;

  /// 期望 SHA256（可空；Phase 8 不强制服务端哈希，留作扩展位）。
  final String? expectedSha256;

  /// 是否默认路由模型（由 RAM 路由在运行时决定，此处默认 false）。
  final bool isDefaultRoute;

  const ModelInfo({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.quant,
    required this.url,
    this.expectedSha256,
    this.isDefaultRoute = false,
  });

  /// 人类可读体积标签，如 `'688MB'`。
  String get sizeLabel => '${sizeBytes ~/ (1024 * 1024)}MB';

  /// UI 元信息行：`{name} · {sizeLabel} · {quant}`（对接 UI-SPEC）。
  String get metaLine => '$name · $sizeLabel · $quant';

  @override
  String toString() => 'ModelInfo($id, $name, $sizeLabel)';
}

/// 预置双模型常量（D-01 单源：仅 ModelScope）。
///
/// URL 写死为 REQUIRMENTS MODEL-01 的两个 ModelScope resolve 地址，
/// 不拼接任何外部输入，杜绝 URL 注入风险。
const List<ModelInfo> kModelScopeModels = <ModelInfo>[
  ModelInfo(
    id: 'minicpm5',
    name: 'MiniCPM5-1B',
    sizeBytes: 688 * 1024 * 1024,
    quant: 'Q4_K_M',
    url:
        'https://www.modelscope.cn/models/OpenBMB/MiniCPM5-1B-GGUF/resolve/master/MiniCPM5-1B-Q4_K_M.gguf',
    isDefaultRoute: true,
  ),
  ModelInfo(
    id: 'qwen3',
    name: 'Qwen3-0.6B',
    sizeBytes: 610 * 1024 * 1024,
    quant: 'Q8_0',
    url:
        'https://www.modelscope.cn/models/Qwen/Qwen3-0.6B-GGUF/resolve/master/Qwen3-0.6B-Q8_0.gguf',
  ),
];

/// 按 [id] 查询预置模型；找不到抛 [ArgumentError]。
ModelInfo modelInfoById(String id) {
  for (final model in kModelScopeModels) {
    if (model.id == id) return model;
  }
  throw ArgumentError('未知模型 id: $id');
}
