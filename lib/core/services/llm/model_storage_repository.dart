import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/local/daos/model_integrity_baselines_dao.dart';

/// 日志器（模块标识）。
final _log = const NebulaLogger('ModelStorageRepository');

/// 模型加载异常（下游统一 catch 转 [AppException]）。
class ModelLoadException implements Exception {
  /// 构造异常。[integrityFailure] 为 true 表示完整性校验失败（文件与基线
  /// 不一致，疑似被篡改），UI 据此给出「删除后重新下载」引导而非笼统报错。
  const ModelLoadException(this.message, {this.integrityFailure = false});

  /// 错误描述。
  final String message;

  /// 是否为完整性校验失败。
  final bool integrityFailure;

  @override
  String toString() => 'ModelLoadException: $message';
}

/// 模型存储仓库。
///
/// 下载完成后的落盘与完整性守门人：SHA256 流式校验（内存安全）→ 原子重命名
/// 为 `.gguf` → 持久化去重键。校验失败**绝不**落盘正式文件。
///
/// 目录与 [SharedPreferences] 懒加载解析（构造可注入，便于测试与 Provider 接线）：
/// 无参构造时首次使用自动解析 `getApplicationSupportDirectory()/models`。
class ModelStorageRepository {
  /// [modelsDir] 模型目录（可注入，测试用）；缺省懒加载应用私有 `models/`。
  /// [prefs] 去重键持久化（可注入，缺省懒加载 [SharedPreferences]）。
  /// [integrityDao] / [integrityDaoProvider] 完整性基线 DAO（v14，实例或惰性
  /// 解析二选一）；缺省时下载完成不锚基线（测试/未接线场景），由 Verifier
  /// 首验 TOFU 补齐。惰性解析保证 storage provider 构建不初始化 Drift。
  ModelStorageRepository([
    Directory? modelsDir,
    SharedPreferences? prefs,
    ModelIntegrityBaselinesDao? integrityDao,
    ModelIntegrityBaselinesDao Function()? integrityDaoProvider,
  ])  : _modelsDir = modelsDir,
        _prefs = prefs,
        _integrityDao = integrityDao,
        _integrityDaoProvider = integrityDaoProvider,
        _resolvedDir = modelsDir;

  final Directory? _modelsDir;
  final SharedPreferences? _prefs;
  final ModelIntegrityBaselinesDao? _integrityDao;
  final ModelIntegrityBaselinesDao Function()? _integrityDaoProvider;
  Directory? _resolvedDir;
  SharedPreferences? _resolvedPrefs;

  static const String _shaKeyPrefix = 'model_sha256_';

  String _shaKey(String id) => '$_shaKeyPrefix$id';

  /// 解析模型目录（懒加载，缓存）。调用方与下载层共用同一目录，保证
  /// `.part` ↔ `.gguf` 路径一致。
  Future<Directory> _dir() async {
    if (_resolvedDir != null) return _resolvedDir!;
    _resolvedDir = _modelsDir ?? await _resolveDefaultDir();
    return _resolvedDir!;
  }

  Future<Directory> _resolveDefaultDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/models');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      _log.info('创建模型目录: ${dir.path}');
    }
    return dir;
  }

  SharedPreferences? get _activePrefs => _resolvedPrefs ?? _prefs;

  /// 读取下载链路已持久化的 digest（v14 之前的模型迁移 seed 用：Verifier
  /// 首验时若 Drift 无基线但此处有值且与实得一致 → 以 `download` 来源锚定）。
  Future<String?> persistedSha256For(String id) async {
    final prefs = _activePrefs;
    if (prefs == null) return null;
    return prefs.getString(_shaKey(id));
  }

  /// 预解析目录与 prefs（供调用方在首次使用前主动触发，避免长时间阻塞）。
  Future<void> ready() async {
    await _dir();
    if (_prefs == null && _resolvedPrefs == null) {
      _resolvedPrefs = await SharedPreferences.getInstance();
    }
  }

  /// 校验并落盘：SHA256 流式校验 → 原子 rename → 去重键持久化 →
  /// **写完整性基线**（v14，`source='download'`）。
  ///
  /// 返回正式落盘路径（`{id}.gguf`）。校验失败（[ModelInfo.expectedSha256] 非空
  /// 且不匹配，或读取异常）时删除 `.part` 并抛 [ModelLoadException]，绝不重命名。
  ///
  /// 注：[ModelInfo.expectedSha256] 为空（Phase 8 不强制服务端哈希）时，
  /// 实得 digest 直接作为 TOFU 基线锚定（仍是当前文件的确定快照）。
  Future<String> verifyAndFinalize(ModelInfo model, String partPath) async {
    final part = File(partPath);
    if (!await part.exists()) {
      throw const ModelLoadException('下载文件不存在，无法校验');
    }

    // 内存安全流式 SHA256（不整文件加载进内存）。
    final digestBytes = await crypto.sha256.bind(part.openRead()).first;
    final digest = digestBytes.toString();

    if (model.expectedSha256 != null && model.expectedSha256 != digest) {
      _log.warning('SHA256 校验失败: ${model.id} 期望 ${model.expectedSha256} 实得 $digest');
      await part.delete();
      throw const ModelLoadException('SHA256 校验失败（文件可能被篡改）');
    }

    final finalPath = await finalPathFor(model);
    final target = File(finalPath);
    if (await target.exists()) {
      // 去重命中：正式文件已存在，直接丢弃 .part。
      await part.delete();
    } else {
      try {
        await part.rename(finalPath);
      } on FileSystemException {
        // 跨卷 rename 失败 → copy + delete fallback，确保最终落盘。
        _log.warning('rename 失败，回退 copy+delete: $finalPath');
        await part.copy(finalPath);
        await part.delete();
      }
    }

    final prefs = _activePrefs;
    if (prefs != null) await prefs.setString(_shaKey(model.id), digest);

    // v14：下载完成即锚定完整性基线（对正式落盘文件取 stat）。此后装载前
    // 校验（ModelIntegrityVerifier）以此基线比对，文件被篡改可检出。
    final dao = _integrityDao ?? _integrityDaoProvider?.call();
    if (dao != null) {
      final stat = await File(finalPath).stat();
      await dao.anchorBaseline(
        id: model.id,
        sha256: digest,
        sizeBytes: stat.size,
        mtimeMs: stat.modified.millisecondsSinceEpoch,
        source: 'download',
      );
    }

    return finalPath;
  }

  /// 去重判定：持久化 digest 非空 + 正式 `.gguf` 存在 + 大小 == [ModelInfo.sizeBytes]。
  ///
  /// 以实际文件为准，不盲信缓存键（防止伪造 sha256 键绕过）。
  Future<bool> isDuplicate(ModelInfo model) async {
    final prefs = _activePrefs;
    if (prefs == null) return false;
    final digest = prefs.getString(_shaKey(model.id));
    if (digest == null || digest.isEmpty) return false;
    final file = File(await finalPathFor(model));
    if (!await file.exists()) return false;
    final size = await file.length();
    return size == model.sizeBytes;
  }

  /// 模型是否已落盘（正式 `.gguf` 存在且非空）。
  ///
  /// 与 [listDownloadedModelIds]（聊天页判断可用性所用）完全同口径——仅以「文件是否
  /// 存在」为准，**不**校验 `size == [ModelInfo.sizeBytes]`。因为 [ModelInfo.sizeBytes]
  /// 是写死的估算值，实际 GGUF 大小几乎不可能精确相等，若沿用 [isDuplicate] 的精确
  /// 大小校验会导致「已下载却显示需下载」的假阴性。完整性由下载流程的 SHA256
  /// 校验（[verifyAndFinalize]）保证，此处只回答 UI 关心的「文件在不在」。
  Future<bool> isModelDownloaded(ModelInfo model) async {
    final file = File(await finalPathFor(model));
    if (!await file.exists()) return false;
    return await file.length() > 0;
  }

  /// 正式落盘路径（`{id}.gguf`）。
  Future<String> finalPathFor(ModelInfo model) => finalPathForId(model.id);

  /// 按模型 id 直接解析正式落盘路径（[finalPathFor] 的轻量入口，供
  /// 设置页校验弹窗等仅有 id 的调用方使用，无需合成 [ModelInfo]）。
  Future<String> finalPathForId(String id) async =>
      '${(await _dir()).path}/$id.gguf';

  /// 内置模型首启安装：从 [ModelInfo.assetPath] 资源拷贝到本地
  /// `models/{id}.gguf`，存在则跳过（幂等，避免重复拷贝）。
  ///
  /// 仅 [ModelInfo.isBundled] 为 true 时由 [ModelManager.load] 调用；资源经
  /// `rootBundle.load` 读取（24MB 量级一次性拷贝，微秒级开销）。
  ///
  /// 迁自 ModelManager._ensureBundled（架构优化：内置安装属模型文件层职责，
  /// 归位本 Repository，ModelManager 不再依赖 rootBundle）。
  Future<void> installBundled(ModelInfo model) async {
    final finalPath = await finalPathFor(model);
    final file = File(finalPath);
    final dir = file.parent;
    if (!await dir.exists()) await dir.create(recursive: true);
    // 内置资源随包分发、不可变，仅需判断目标文件是否存在即可保证幂等，
    // 避免按 sizeBytes 比对（声明值可能与真实文件字节数存在偏差）导致每次启动重拷。
    if (await file.exists()) return;
    final data = await rootBundle.load(model.assetPath!);
    // ByteData.buffer 可能共享底层 ByteBuffer，必须按 offsetInBytes/lengthInBytes
    // 截取，否则可能写出多余字节或损坏 GGUF 文件。
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    _log.info('内置模型已安装: $finalPath');
  }

  /// 扫描已下载模型 id 列表（目录内 `*.gguf` 文件名去扩展名）。
  Future<List<String>> listDownloadedModelIds() async {
    final dir = await _dir();
    if (!await dir.exists()) return const <String>[];
    final entries = await dir.list().toList();
    final ids = <String>[];
    for (final entry in entries) {
      if (entry is File && entry.path.endsWith('.gguf')) {
        ids.add(p.basenameWithoutExtension(entry.path));
      }
    }
    return ids;
  }

  /// 按 id 直接定位已落盘 GGUF 的真实字节数，供用户自带模型合成 [ModelInfo] 时
  /// 做内存预检。文件不存在返回 0（调用方据此保守处理，不阻断加载流程）。
  Future<int> sizeBytesForId(String id) async {
    final file = File('${(await _dir()).path}/$id.gguf');
    if (!await file.exists()) return 0;
    return file.length();
  }
}
