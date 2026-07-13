/// 端侧模型领域模型（Phase 8 下载链路）。
///
/// 仅描述元数据与本地落盘命名，不持有任何推理/加载逻辑。
/// 模型权重实体文件（.gguf）由 [ModelDownloadRepository] / [ModelStorageRepository] 管理。
library;

/// 单个端侧模型的描述。
///
/// [url] 来自 ModelScope 固定 resolve 地址（D-01 单源，禁止拼接外部输入）。
class ModelInfo {
  /// 模型唯一标识（如 `'minicpm5'` / `'qwen3'` / `'minilm_embed'`）。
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

  /// 是否为语义向量（embedding）模型（区别于 chat 模型）。
  ///
  /// 由 [DynamicContextSelector]（09-05）路由到 embedding 槽（09-01 D-02），
  /// 不误入 chat 槽；扫描白名单亦据此标记（[ModelScanner.isEmbeddingOf]）。
  final bool isEmbedding;

  /// 覆盖 [metaLine] 前缀的展示标签（如 `'Embedding 语义模型'`）。
  ///
  /// 为空时回退到 [name]。仅 embedding 卡等需要自定义前缀的场景使用。
  final String? displayTag;

  /// 是否随 App 内置打包（免运行时下载）。
  ///
  /// bundled 模型在首次加载时由 [ModelManager] 从 [assetPath] 资源拷贝到
  /// 本地 `models/` 目录后加载（09-04 决策：embedding 模型内置，省去下载 UI）。
  final bool isBundled;

  /// 内置资源路径（[isBundled] 为 true 时非空），如
  /// `'assets/models/all-MiniLM-L6-v2-Q8_0.gguf'`。
  final String? assetPath;

  const ModelInfo({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.quant,
    required this.url,
    this.expectedSha256,
    this.isEmbedding = false,
    this.displayTag,
    this.isBundled = false,
    this.assetPath,
  });

  /// 人类可读体积标签，如 `'688MB'`。
  String get sizeLabel => '${sizeBytes ~/ (1024 * 1024)}MB';

  /// UI 元信息行：`{displayTag ?? name} · {sizeLabel} · {quant}`（对接 UI-SPEC）。
  String get metaLine => '${displayTag ?? name} · $sizeLabel · $quant';

  @override
  String toString() => 'ModelInfo($id, $name, $sizeLabel)';
}

/// 预置双模型常量（D-01 单源：仅 ModelScope）。
///
/// URL 写死为 REQUIRMENTS MODEL-01 的 ModelScope resolve 地址，
/// 不拼接任何外部输入，杜绝 URL 注入风险。
const List<ModelInfo> kModelScopeModels = <ModelInfo>[
  // 注：原 `OpenBMB/MiniCPM5-1B-GGUF` 仓库仅提供 base（预训练）权重，无 instruct
  // 变体，喂 ChatML 指令模板会全程吐乱码（已实测）。故 minicpm5 槽改指向已验证可用
  // 的小型指令模型 Qwen2.5-0.5B-Instruct（llama.cpp 生态支持最充分、指令遵循最稳）。
  ModelInfo(
    id: 'minicpm5',
    name: 'Qwen2.5-0.5B-Instruct',
    sizeBytes: 491 * 1024 * 1024,
    quant: 'Q4_K_M',
    url:
        'https://www.modelscope.cn/models/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/master/qwen2.5-0.5b-instruct-q4_k_m.gguf',
  ),
  ModelInfo(
    id: 'qwen3',
    name: 'Qwen2.5-1.5B-Instruct',
    sizeBytes: 1117 * 1024 * 1024,
    quant: 'Q4_K_M',
    url:
        'https://www.modelscope.cn/models/qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/master/qwen2.5-1.5b-instruct-q4_k_m.gguf',
  ),
  ModelInfo(
    id: 'minilm_embed',
    name: 'all-MiniLM-L6-v2',
    sizeBytes: 24 * 1024 * 1024,
    quant: 'Q8_0',
    url: '', // 内置模型无需下载
    isBundled: true,
    assetPath: 'assets/models/all-MiniLM-L6-v2-Q8_0.gguf',
    isEmbedding: true,
    displayTag: 'Embedding 语义模型',
  ),
];

/// 按 [id] 查询预置模型；找不到抛 [ArgumentError]。
ModelInfo modelInfoById(String id) {
  for (final model in kModelScopeModels) {
    if (model.id == id) return model;
  }
  throw ArgumentError('未知模型 id: $id');
}
