import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// 日志器（模块标识）。
final _log = const NebulaLogger('ModelScanner');

/// GGUF 文件魔数（4 字节 ASCII `GGUF`）。
const List<int> _ggufMagic = <int>[0x47, 0x47, 0x55, 0x46];

/// 单个扫描到的端侧模型（仅元数据，未加载）。
///
/// **不含 SHA256**（2026-09-01 轻量化）：完整性校验由
/// [ModelManager.load] 装载前经 ModelIntegrityVerifier 按需对目标模型
/// 执行（哈希缓存基线比对），扫描只做枚举（魔数 + size + 文件名解析），
/// 避免 GB 级多模型全量哈希拖慢每次扫描（实测 3 个模型 >5s）。
class ScannedModel {
  /// 模型 id（文件名去扩展名），如 `minicpm5`。
  final String id;

  /// 原始文件名，如 `MiniCPM5-1B-Q4_K_M.gguf`。
  final String fileName;

  /// 文件字节数。
  final int sizeBytes;

  /// 量化方案（从文件名解析，未知为 null）。
  final String? quant;

  /// 是否为语义向量（embedding）模型。
  ///
  /// 由白名单 [ModelScanner.isEmbeddingOf] 根据 id 标记，用于区分
  /// chat 与 embedding 模型（09-04 D-01）。
  final bool isEmbedding;

  const ScannedModel({
    required this.id,
    required this.fileName,
    required this.sizeBytes,
    this.quant,
    this.isEmbedding = false,
  });

  /// 人类可读体积标签，如 `'688MB'`。
  String get sizeLabel => '${sizeBytes ~/ (1024 * 1024)}MB';
}

/// 模型目录扫描器（08-07，2026-09-01 轻量化）。
///
/// 仅扫描 + GGUF 头解析，**不**算 SHA256、**不**自动 load。完整性校验由
/// [ModelManager.load] 装载前经 ModelIntegrityVerifier 按需执行
/// （哈希基线比对，只验待加载文件）；扫描枚举保持秒级。
class ModelScanner {
  /// 扫描 [dir] 内所有 `*.gguf` 文件，返回解析后的模型列表。
  ///
  /// 非 GGUF 文件（魔数不匹配）直接跳过，不计入结果；目录不存在返回空列表。
  Future<List<ScannedModel>> scanDirectory(Directory dir) async {
    _log.debug('scanDirectory 开始: ${dir.path}');
    if (!dir.existsSync()) return const <ScannedModel>[];
    final out = <ScannedModel>[];
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      if (!entity.path.endsWith('.gguf')) continue;
      if (!await _isGguf(entity)) continue;
      final bytes = await entity.length();
      final name = p.basename(entity.path);
      final id = p.basenameWithoutExtension(entity.path);
      out.add(
        ScannedModel(
          id: id,
          fileName: name,
          sizeBytes: bytes,
          quant: _extractQuant(name),
          isEmbedding: isEmbeddingOf(id),
        ),
      );
    }
    _log.debug('scanDirectory 完成: ${out.length} 个模型');
    return out;
  }

  /// 校验文件头魔数是否为合法 GGUF。
  Future<bool> _isGguf(File file) async {
    final raf = file.openSync();
    try {
      final magic = raf.readSync(4);
      if (magic.length < 4) return false;
      for (var i = 0; i < 4; i++) {
        if (magic[i] != _ggufMagic[i]) return false;
      }
      return true;
    } on Object catch (e) {
      _log.warning('读取文件头失败: $e');
      return false;
    } finally {
      await raf.close();
    }
  }

  /// 从文件名正则提取量化标识（如 `Q4_K_M` / `Q8_0`），无则 null。
  ///
  /// 部分官方 GGUF 仓库使用小写量化名（如 `q4_k_m`），故正则大小写不敏感，
  /// 并统一转大写输出，使调用方无需关心文件名大小写。
  String? _extractQuant(String fileName) {
    final match =
        RegExp(r'Q\d+(?:_[A-Z0-9]+)*', caseSensitive: false)
            .firstMatch(fileName);
    return match?.group(0)?.toUpperCase();
  }

  /// embedding 模型白名单判定（RESEARCH §2.7 推荐方案，不读 GGUF metadata）。
  ///
  /// 仅按 id 判定，避免解析 GGUF 头的开销与兼容风险。
  bool isEmbeddingOf(String id) => id == 'minilm_embed';
}

/// 模型扫描状态（驱动手动导入区与已检测列表）。
sealed class ModelScanState {
  const ModelScanState();
}

/// 空闲（尚未扫描）。
final class ModelScanIdle extends ModelScanState {
  const ModelScanIdle();
}

/// 扫描中。
final class ModelScanScanning extends ModelScanState {
  const ModelScanScanning();
}

/// 扫描完成（含结果列表）。
final class ModelScanDone extends ModelScanState {
  /// 扫描到的模型列表（空表示未扫描到）。
  final List<ScannedModel> models;

  const ModelScanDone(this.models);
}

/// 模型扫描器 Provider（无状态，可注入 Fake）。
final modelScannerProvider = Provider<ModelScanner>((ref) => ModelScanner());

/// 模型扫描 Notifier：封装 [ModelScanner] 调用，向 UI 暴露 [ModelScanState]。
class ModelScanNotifier extends Notifier<ModelScanState> {
  late final ModelScanner _scanner;

  @override
  ModelScanState build() {
    _scanner = ref.watch(modelScannerProvider);
    return const ModelScanIdle();
  }

  /// 扫描应用私有 `models/` 目录，结果流入 [ModelScanDone]。
  Future<void> scan() async {
    // 诊断边界日志：卡在 path_provider 平台通道还是目录枚举一目了然。
    _log.info('scan() 开始');
    state = const ModelScanScanning();
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/models');
      state = ModelScanDone(await _scanner.scanDirectory(dir));
      _log.info('scan() 完成');
    } on Object catch (e) {
      _log.warning('扫描模型目录失败: $e');
      state = const ModelScanDone(<ScannedModel>[]);
    }
  }
}

/// 模型扫描 Notifier Provider。
final modelScanNotifierProvider =
    NotifierProvider<ModelScanNotifier, ModelScanState>(
  ModelScanNotifier.new,
);
