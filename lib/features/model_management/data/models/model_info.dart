/// 兼容转发层（Phase 1b 起 [ModelInfo] 的 canonical 定义已迁移至 core）。
///
/// [ModelInfo] 现位于 `lib/core/services/llm/model_info.dart`；本文件保留
/// 预置模型常量 [kModelScopeModels] 与查询 [modelInfoById]，供 feature 业务层
/// （Provider）使用。feature 下 LLM 代码除 UI / 业务层将逐步废弃，本转发层为
/// 过渡兼容，避免大面积 import 路径改动。

library;

import 'package:nebula_flutter/core/services/llm/model_info.dart';
export '../../../../core/services/llm/model_info.dart';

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
