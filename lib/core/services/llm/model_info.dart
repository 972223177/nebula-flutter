/// 端侧模型领域模型（LLM core 的 canonical 定义）。
///
/// ⚠️ 架构约定（Phase 1b 起）：所有 LLM 相关类型以 `lib/core/services/llm/`
/// 为单一事实源；feature 下 LLM 代码除 UI / 业务层将逐步废弃。`ModelInfo`
/// 原本位于 `features/model_management/data/models/model_info.dart`，现已迁移
/// 至本文件，原 feature 位置改为 `export` 转发层（保留预置常量）。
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
